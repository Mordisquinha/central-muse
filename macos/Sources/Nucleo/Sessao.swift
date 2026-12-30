import AppKit
import Observation
import WebKit

/// Onde a página fica quando nenhuma tela a mostra. O Muse só desenha o que está "visível",
/// então esta janela fica fora de qualquer monitor, transparente, e se declara visível.
final class Bastidor: NSWindow {
    static let origem = NSPoint(x: -30000, y: -30000)

    init() {
        super.init(contentRect: NSRect(origin: Self.origem, size: NSSize(width: 1280, height: 860)), styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        isExcludedFromWindowsMenu = true
        collectionBehavior = [.transient, .ignoresCycle]
        canHide = false
        alphaValue = 0
        contentView = NSView(frame: NSRect(origin: .zero, size: frame.size))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override var occlusionState: NSWindow.OcclusionState { .visible }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func guardar(_ pagina: WKWebView) {
        guard let fundo = contentView else { return }
        pagina.frame = fundo.bounds
        pagina.autoresizingMask = [.width, .height]
        fundo.addSubview(pagina)
        orderFrontRegardless()
        setFrameOrigin(Self.origem)
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }
}

/// Uma conta aberta: página oficial do Muse num cofre web só dela.
@Observable
public final class Sessao: NSObject, Identifiable {
    public let id: UUID
    public private(set) var situacao: Situacao = .carregando
    public private(set) var pedidos: [Pedido] = []
    public private(set) var vistoEm: [String: Date] = [:]
    public private(set) var webView: WKWebView?
    /// Último avatar visto deste agente, guardado em disco para aparecer já na abertura.
    public private(set) var avatar: URL?
    /// O nome do agente, como o Muse o escreve.
    public private(set) var nomeNoMuse: String?
    /// Janela que a página abriu (login com outro serviço, por exemplo).
    public var janelaExtra: WKWebView?

    @ObservationIgnored private let endereco: Endereco
    @ObservationIgnored private let cofre: WKWebsiteDataStore
    @ObservationIgnored private var lendo = false
    @ObservationIgnored private lazy var bastidor = Bastidor()
    /// Lugares na tela que podem mostrar a página. Na troca de telas há dois por um instante.
    @ObservationIgnored private var palcos: [Lugar] = []
    private struct Lugar { weak var vista: NSView? }
    @ObservationIgnored private var avatarNaPagina: String?
    @ObservationIgnored private let pastaDeAvatares: URL
    @ObservationIgnored private static let mundo = WKContentWorld.world(name: "central-muse")

    public nonisolated static let pastaPadraoDeAvatares = URL.applicationSupportDirectory.appending(path: "Central Muse/avatares")

    public init(id: UUID, endereco: Endereco, cofre: WKWebsiteDataStore? = nil, avatares: URL = Sessao.pastaPadraoDeAvatares) {
        self.id = id
        self.endereco = endereco
        self.cofre = cofre ?? WKWebsiteDataStore(forIdentifier: id)
        pastaDeAvatares = avatares
        super.init()
        avatar = arquivosDeAvatar().first
    }

    // MARK: Ciclo de vida

    public func abrir() {
        guard webView == nil else { return }
        let ajuste = WKWebViewConfiguration()
        ajuste.websiteDataStore = cofre
        ajuste.preferences.inactiveSchedulingPolicy = .none
        ajuste.preferences.isElementFullscreenEnabled = true
        let pagina = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 900), configuration: ajuste)
        pagina.navigationDelegate = self
        pagina.uiDelegate = self
        pagina.allowsBackForwardNavigationGestures = true
        pagina.underPageBackgroundColor = .clear
        // O Muse só desenha a página "visível". Isto (API privada do WebKit) evita que
        // uma janela coberta por outro app congele os agentes.
        let semOclusao = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        if pagina.responds(to: semOclusao) {
            typealias Funcao = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(pagina.method(for: semOclusao), to: Funcao.self)(pagina, semOclusao, false)
        }
        webView = pagina
        acomodar()
        situacao = .carregando
        irParaInicio()
    }

    public func pausar() {
        webView?.stopLoading()
        webView?.removeFromSuperview()
        bastidor.orderOut(nil)
        webView = nil
        janelaExtra = nil
        guardar([])
        situacao = .pausada
    }

    func registrar(_ palco: NSView) {
        guard !palcos.contains(where: { $0.vista === palco }) else { return }
        palcos.append(Lugar(vista: palco))
    }

    func retirar(_ palco: NSView) { palcos.removeAll { $0.vista === palco || $0.vista == nil } }

    /// Põe a página onde ela deve estar: no lugar mais novo que está numa janela visível ou, sem nenhum, nos bastidores.
    public func acomodar() {
        guard let webView else { return }
        let naTela = palcos.reversed().compactMap(\.vista).first { v in v.window.map { $0.isVisible && !$0.isMiniaturized } ?? false }
        if let naTela {
            guard webView.superview !== naTela else { return }
            webView.frame = naTela.bounds
            webView.autoresizingMask = [.width, .height]
            naTela.addSubview(webView)
        } else if webView.superview !== bastidor.contentView {
            bastidor.guardar(webView)
        }
    }

    public func irParaInicio() { webView?.load(URLRequest(url: endereco.inicio)) }

    public func recarregar() {
        guard let webView else { return }
        if webView.url == nil { irParaInicio() } else { webView.reload() }
    }

    // MARK: Leitura

    public func ler() async {
        guard let webView, !lendo else { return }
        if case .falha = situacao { return }
        if webView.isLoading && situacao == .carregando { return }
        guard endereco.permitePonte(webView.url) else {
            guardar([])
            situacao = webView.url == nil ? .carregando : .foraDoMuse
            return
        }
        lendo = true
        defer { lendo = false }
        guard let json = await chamar("JSON.stringify(p.estado())"),
              let leitura = try? JSONDecoder().decode(Leitura.self, from: Data(json.utf8)),
              self.webView === webView else { return }
        guardar(leitura.pedidos)
        if let nome = leitura.nome { nomeNoMuse = nome }
        await atualizarAvatar(leitura.avatar)
        situacao = switch leitura.situacao {
        case "entrar": .entrar
        case "pronto": .pronto
        case "trabalhando": .trabalhando
        default: .desconhecida
        }
    }

    // MARK: Avatar

    private func arquivosDeAvatar() -> [URL] {
        let todos = (try? FileManager.default.contentsOfDirectory(at: pastaDeAvatares, includingPropertiesForKeys: nil)) ?? []
        return todos.filter { $0.lastPathComponent.hasPrefix(id.uuidString) && $0.pathExtension == "mp4" }
    }

    /// Só baixa quando a página troca de vídeo. Sem vídeo na tela, mantém o último.
    private func atualizarAvatar(_ novo: String?) async {
        guard let novo, novo != avatarNaPagina,
              let base64 = await chamar("p.baixarAvatar(endereco)", ["endereco": novo]),
              let dados = Data(base64Encoded: base64), !dados.isEmpty else { return }
        avatarNaPagina = novo
        // O nome muda junto com o conteúdo, para a tela saber que trocou.
        let destino = pastaDeAvatares.appending(path: "\(id.uuidString)-\(Self.resumo(dados)).mp4")
        guard destino.lastPathComponent != avatar?.lastPathComponent else { return }
        let velhos = arquivosDeAvatar()
        do {
            try FileManager.default.createDirectory(at: pastaDeAvatares, withIntermediateDirectories: true)
            try dados.write(to: destino, options: .atomic)
        } catch { return }
        avatar = destino
        for velho in velhos where velho.lastPathComponent != destino.lastPathComponent {
            try? FileManager.default.removeItem(at: velho)
        }
    }

    public func apagarAvatar() {
        arquivosDeAvatar().forEach { try? FileManager.default.removeItem(at: $0) }
        avatar = nil
        avatarNaPagina = nil
    }

    private static func resumo(_ dados: Data) -> String {
        String(dados.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1) }, radix: 16)
    }

    /// Com a leitura desligada nos ajustes, nada da página é inspecionado.
    public func esquecerLeitura() {
        guardar([])
        if webView != nil { situacao = .desconhecida }
    }

    private func guardar(_ novos: [Pedido]) {
        guard novos != pedidos else { return }
        let agora = Date.now
        vistoEm = Dictionary(novos.map { ($0.id, vistoEm[$0.id] ?? agora) }, uniquingKeysWith: { a, _ in a })
        pedidos = novos
    }

    // MARK: Ações, sempre a partir de um clique da pessoa

    public func entregar(_ texto: String, apertar: Bool) async -> Entrega {
        guard webView != nil else { return .naoEnviado("Agente pausado") }
        guard let escrita = await chamar("p.escrever(texto)", ["texto": texto]) else { return .naoEnviado("Página fora do Muse") }
        guard escrita == "ok" else { return .naoEnviado(Self.motivo(escrita)) }
        guard apertar else { return .preenchido }

        var clique = "desligado"
        for _ in 0..<15 where clique == "desligado" {
            try? await Task.sleep(for: .milliseconds(200))
            clique = await chamar("p.apertarEnviar(texto)", ["texto": texto]) ?? "sem_campo"
        }
        // Texto ficou no campo: a pessoa vê e decide. O app não tenta de novo.
        guard clique == "ok" else { return .naoEnviado("\(Self.motivo(clique)). O texto ficou no campo") }

        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(200))
            if await chamar("p.conferir(texto)", ["texto": texto]) == "enviado" { return .enviado }
        }
        return .incerto("Cliquei em enviar, mas a página não confirmou")
    }

    /// Devolve `nil` se o botão certo foi apertado, ou o motivo da recusa.
    public func decidir(_ pedido: Pedido, _ opcao: Opcao) async -> String? {
        let r = await chamar("p.decidir(id, nome)", ["id": pedido.id, "nome": opcao.rotulo]) ?? "sumiu"
        if r == "ok" {
            guardar(pedidos.filter { $0.id != pedido.id })
            return nil
        }
        return Self.motivo(r)
    }

    public func diagnostico() async -> String {
        await chamar("JSON.stringify(p.diagnostico(), null, 2)") ?? "A página atual não é a do Muse, então nada foi lido."
    }

    private static func motivo(_ codigo: String) -> String {
        switch codigo {
        case "entrar": "Precisa entrar na conta"
        case "sem_campo": "Não achei o campo de mensagem"
        case "rascunho": "Já existe um rascunho no campo"
        case "nao_escreveu": "A página não aceitou o texto"
        case "mudou": "O texto do campo mudou"
        case "sem_botao": "Não achei o botão de enviar"
        case "desligado": "O botão está desativado na página"
        case "sumiu": "O pedido mudou ou já foi respondido"
        case "ambiguo": "Há pedidos iguais. Responda na conversa"
        default: "Falha inesperada"
        }
    }

    private func chamar(_ expressao: String, _ valores: [String: Any] = [:]) async -> String? {
        guard let webView, endereco.permitePonte(webView.url) else { return nil }
        // A página pode ter navegado entre a checagem acima e a execução: o próprio script confere de novo.
        let hospedes = endereco.hospedes.map { "'\($0)'" }.joined(separator: ",")
        let corpo = "if (![\(hospedes)].includes(location.hostname)) return null; const p = (globalThis.__ponte ??= \(Ponte.fonte)); return \(expressao);"
        return try? await webView.callAsyncJavaScript(corpo, arguments: valores, contentWorld: Self.mundo) as? String
    }
}

enum Ponte {
    static let fonte: String = {
        let noApp = Bundle.main.url(forResource: "ponte", withExtension: "js")
        let noProjeto = URL(filePath: #filePath).appending(path: "../../../../compartilhado/ponte.js").standardized
        guard let texto = try? String(contentsOf: noApp ?? noProjeto, encoding: .utf8) else {
            preconditionFailure("ponte.js não está no pacote do app")
        }
        return texto.trimmingCharacters(in: .whitespacesAndNewlines)
    }()
}

// MARK: - Navegação

extension Sessao: WKNavigationDelegate {
    public func webView(_ webView: WKWebView, decidePolicyFor acao: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = acao.request.url, let esquema = url.scheme?.lowercased() else { return .cancel }
        if ["mailto", "tel"].contains(esquema) {
            if acao.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
            return .cancel
        }
        // `hatch://` e afins abririam o app oficial com a conta errada.
        return ["https", "http", "about", "blob", "data"].contains(esquema) ? .allow : .cancel
    }

    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if webView === self.webView { situacao = .carregando }
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        if situacao == .carregando { situacao = .desconhecida }
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        falhou(webView, error)
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        falhou(webView, error)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    private func falhou(_ pagina: WKWebView, _ erro: any Error) {
        let e = erro as NSError
        // Cancelamento e troca de política são parte normal do login.
        guard pagina === webView, e.code != NSURLErrorCancelled, !(e.domain == "WebKitErrorDomain" && e.code == 102) else { return }
        guardar([])
        situacao = .falha(e.localizedDescription)
    }
}

extension Sessao: WKUIDelegate {
    public func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                        for acao: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Link comum que abre aba nova vai para o navegador. Janela criada por script (login) fica aqui, no mesmo cofre.
        if acao.navigationType == .linkActivated, let url = acao.request.url, ["http", "https"].contains(url.scheme) {
            NSWorkspace.shared.open(url)
            return nil
        }
        let extra = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 680), configuration: configuration)
        extra.navigationDelegate = self
        extra.uiDelegate = self
        janelaExtra = extra
        return extra
    }

    public func webViewDidClose(_ webView: WKWebView) {
        if webView === janelaExtra { janelaExtra = nil }
    }

    public func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                        initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let painel = NSOpenPanel()
        painel.allowsMultipleSelection = parameters.allowsMultipleSelection
        painel.canChooseDirectories = parameters.allowsDirectories
        return await painel.begin() == .OK ? painel.urls : nil
    }

    public func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                        initiatedByFrame frame: WKFrameInfo) async {
        _ = await perguntar(message, botoes: ["OK"])
    }

    public func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                        initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await perguntar(message, botoes: ["OK", "Cancelar"])
    }

    private func perguntar(_ mensagem: String, botoes: [String]) async -> Bool {
        let alerta = NSAlert()
        alerta.messageText = mensagem
        botoes.forEach { alerta.addButton(withTitle: $0) }
        guard let janela = NSApp.mainWindow else { return false }
        return await alerta.beginSheetModal(for: janela) == .alertFirstButtonReturn
    }
}
