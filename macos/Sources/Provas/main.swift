// Provas sem janela. Usa a página de ensaio local e, no fim, só ABRE a página pública do Muse.
// Nada é digitado, clicado ou enviado no Muse de verdade.
import AppKit
@testable import Nucleo
import SwiftUI
import WebKit

let argumentos = CommandLine.arguments
let base = URL(string: argumentos[1])!
let pastaDasFotos = URL(filePath: argumentos[2])
var falhas = 0, total = 0

func prova(_ nome: String, _ ok: Bool, _ detalhe: @autoclosure () -> String = "") {
    total += 1
    if !ok { falhas += 1 }
    print("\(ok ? "OK    " : "FALHOU") \(nome)\(ok ? "" : " → \(detalhe())")")
}

func espera(_ segundos: Double) async { try? await Task.sleep(for: .seconds(segundos)) }

func ensaio(_ consulta: String, id: UUID = UUID(), cofre: WKWebsiteDataStore? = .nonPersistent()) async -> Sessao {
    let url = URL(string: "index.html?\(consulta)", relativeTo: base)!.absoluteURL
    let s = Sessao(id: id, endereco: Endereco(inicio: url, hospedes: ["127.0.0.1"]), cofre: cofre)
    s.abrir()
    await pronta(s)
    return s
}

func pronta(_ s: Sessao) async {
    for _ in 0..<60 {
        await espera(0.1)
        await s.ler()
        if ![.carregando, .desconhecida].contains(s.situacao) { return }
    }
}

func js(_ s: Sessao, _ codigo: String) async -> String {
    (try? await s.webView?.callAsyncJavaScript(codigo, contentWorld: .page) as? String) ?? "nulo"
}
func registro(_ s: Sessao) async -> String { await js(s, "return registro.join(' ; ')") }

func provasDeMensagem() async {
    let texto = "Olá, agente!\nSegunda linha com \"aspas\" e `crase` ${x} 🎉"
    for campo in ["textarea", "editavel"] {
        let s = await ensaio("campo=\(campo)")
        prova("status pronto (\(campo))", s.situacao == .pronto, "\(s.situacao)")
        let e = await s.entregar(texto, apertar: true)
        prova("envia uma vez só (\(campo))", e == .enviado, e.texto)
        let r = await registro(s)
        prova("texto chega inteiro (\(campo))", r.split(whereSeparator: \.isWhitespace) == ("enviou: " + texto).split(whereSeparator: \.isWhitespace), r)
    }
    let p = await ensaio("campo=textarea")
    let e = await p.entregar("só preencher", apertar: false)
    let r = await registro(p)
    prova("só preencher não envia", e == .preenchido && r.isEmpty, r)

    let d = await ensaio("rascunho")
    let ed = await d.entregar("novo", apertar: true)
    let campo = await js(d, "return document.querySelector('form textarea').value"), rd = await registro(d)
    prova("rascunho é preservado", ed != .enviado && campo == "texto que eu já tinha escrito" && rd.isEmpty, campo)

    let sb = await ensaio("sembotao")
    let esb = await sb.entregar("oi", apertar: true)
    prova("sem botão, avisa em vez de fingir", { if case .naoEnviado = esb { true } else { false } }(), esb.texto)

    let em = await ensaio("emperra")
    let eem = await em.entregar("oi", apertar: true)
    let rem = await registro(em)
    prova("sem confirmação, diz incerto e não repete", { if case .incerto = eem { true } else { false } }() && rem == "enviou: oi", "\(eem.texto) / \(rem)")

    let t = await ensaio("trabalhando")
    prova("status trabalhando", t.situacao == .trabalhando, "\(t.situacao)")
}

func provasDePedido() async {
    let s = await ensaio("pedidos&iscas")
    prova("acha 2 pedidos e ignora 3 iscas", s.pedidos.map(\.titulo) == ["Enviar e-mail para fornecedor", "Comprar passagem de teste"], "\(s.pedidos.map(\.titulo))")
    for _ in 0..<5 { await s.ler() }
    let antes = await registro(s)
    prova("ler nunca aperta nada", antes.isEmpty, antes)
    guard let p = s.pedidos.first, let uma = p.opcoes.first(where: { $0.rotulo == "Permitir uma vez" }) else { return prova("opções do pedido", false) }
    prova("marca o 'sempre' como diferente", p.opcoes.filter(\.sempre).map(\.rotulo) == ["Sempre permitir"])
    let erro = await s.decidir(p, uma)
    let r = await registro(s)
    prova("aprova só o pedido certo", erro == nil && r == "Permitir uma vez: Enviar e-mail para fornecedor", r)
    let repetido = await s.decidir(p, uma)
    prova("segundo clique no mesmo pedido é recusado", repetido != nil)

    let v = await ensaio("pedidos")
    if let lido = v.pedidos.first {
        _ = await js(v, "document.querySelector('.c p').textContent = 'Assunto: OUTRO'; return ''")
        let e = await v.decidir(lido, lido.opcoes[0])
        let rv = await registro(v)
        prova("pedido que mudou na tela não é aprovado", e != nil && rv.isEmpty, rv)
    }
    let g = await ensaio("iguais")
    prova("pedidos iguais são ambíguos", g.pedidos.count == 2 && g.pedidos.allSatisfy(\.ambiguo), "\(g.pedidos.count)")
    if let x = g.pedidos.first {
        let e = await g.decidir(x, x.opcoes[0])
        let rg = await registro(g)
        prova("ambíguo não é apertado", e != nil && rg.isEmpty, rg)
    }
}

func provasDeCofre() async {
    let a = UUID(), b = UUID()
    let sa = await ensaio("entrar", id: a, cofre: nil), sb = await ensaio("entrar", id: b, cofre: nil)
    prova("sem login pede para entrar e não lê botões", sa.situacao == .entrar && sa.pedidos.isEmpty, "\(sa.situacao)")
    _ = await js(sa, "document.cookie='sessao=1; max-age=86400'; localStorage.x='a'; return ''")
    sa.recarregar(); sb.recarregar()
    await espera(0.6)
    await pronta(sa); await pronta(sb)
    prova("login de uma conta não vaza para outra", sa.situacao == .pronto && sb.situacao == .entrar, "\(sa.situacao) \(sb.situacao)")
    await espera(1.5)
    sa.pausar()
    let volta = await ensaio("entrar", id: a, cofre: nil)
    let local = await js(volta, "return localStorage.x ?? 'vazio'")
    prova("login continua depois de fechar a página", volta.situacao == .pronto && local == "a", "\(volta.situacao) \(local)")
    volta.pausar(); sb.pausar()
    Limpeza.cofres += [a, b]
}

enum Limpeza { static var cofres: [UUID] = [] }

/// Janela que o sistema não pode puxar de volta para a tela.
final class JanelaForaDaTela: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    /// O WebKit pergunta isto para decidir se a página está visível.
    var fingirVisivel = false
    override var occlusionState: NSWindow.OcclusionState { fingirVisivel ? .visible : super.occlusionState }
}

typealias Captura = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

func fotografar(_ nome: String, _ vista: some View, _ tamanho: NSSize, escuro: Bool, antes: () async -> Void = {}) async {
    let janela = JanelaForaDaTela(contentRect: NSRect(origin: .init(x: -30000, y: -30000), size: tamanho),
                                  styleMask: [.titled, .fullSizeContentView, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    janela.isReleasedWhenClosed = false
    janela.appearance = NSAppearance(named: escuro ? .darkAqua : .aqua)
    janela.collectionBehavior = [.transient, .ignoresCycle]
    janela.contentView = NSHostingView(rootView: vista)
    janela.setContentSize(tamanho)
    // Invisível até ter certeza de que não caiu em nenhum monitor.
    janela.alphaValue = 0
    janela.orderFrontRegardless()
    janela.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    await espera(0.3)
    defer { janela.contentView = nil; janela.orderOut(nil) }
    guard !NSScreen.screens.contains(where: { $0.frame.intersects(janela.frame) }) else { return print("foto \(nome) cancelada: janela na tela") }
    janela.alphaValue = 1
    await espera(2)
    await antes()
    guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
          let imagem = unsafeBitCast(f, to: Captura.self)(.null, 1 << 3, UInt32(janela.windowNumber), 1 << 0)?.takeRetainedValue() else { return print("foto \(nome) falhou") }
    try? NSBitmapImageRep(cgImage: imagem).representation(using: .png, properties: [:])?.write(to: pastaDasFotos.appending(path: "\(nome).png"))
}

func provasDaCentral() async {
    let arquivo = URL.temporaryDirectory.appending(path: "provas-\(UUID()).json")
    let livro = LivroDeContas(arquivo: arquivo)
    let url = URL(string: "index.html?pedidos", relativeTo: base)!.absoluteURL
    let c = Central(livro: livro, endereco: Endereco(inicio: url, hospedes: ["127.0.0.1"]), cofre: { _ in .nonPersistent() })
    for i in 1...12 { c.adicionar(nome: "Ensaio \(i)", cor: Cor.allCases[i % 24]) }
    await espera(1.5)
    for s in c.sessoes.values { await pronta(s) }
    prova("12 contas abertas juntas", c.sessoes.values.allSatisfy { $0.situacao == .pronto })
    prova("caixa única junta os pedidos de todas", c.pendencias.count == 24, "\(c.pendencias.count)")
    c.foraDoDisparo = Set(c.contas.suffix(9).map(\.id))
    await c.disparar("mensagem de ensaio", apertar: true)
    var recebidas = 0
    for s in c.sessoes.values where await registro(s) == "enviou: mensagem de ensaio" { recebidas += 1 }
    prova("envio vai só para os 3 escolhidos", recebidas == 3 && c.entregas.count == 3, "\(recebidas)")
    prova("lista de contas volta do disco", (try? livro.ler().count) == 12)
    c.lugar = .aprovacoes
    try? "isto não é json".write(to: arquivo, atomically: true, encoding: .utf8)
    let ruim = Central(livro: livro, cofre: { _ in .nonPersistent() })
    ruim.adicionar(nome: "x", cor: .azul)
    prova("lista ilegível não é sobrescrita", (try? String(contentsOf: arquivo, encoding: .utf8)) == "isto não é json")
    try? FileManager.default.removeItem(at: arquivo)
}

func provasDoNome() async {
    let arquivo = URL.temporaryDirectory.appending(path: "nome-\(UUID()).json")
    let livro = LivroDeContas(arquivo: arquivo)
    let url = URL(string: "index.html?nome=Lasanha", relativeTo: base)!.absoluteURL
    let c = Central(livro: livro, endereco: Endereco(inicio: url, hospedes: ["127.0.0.1"]), cofre: { _ in .nonPersistent() })
    c.adicionarAgente()
    let s = c.sessoes.values.first!
    prova("agente entra sem pedir nome", c.contas.first?.nome == Conta.semNome)
    await pronta(s)
    c.adotarNomes()
    prova("nome vem do Muse e fica gravado", c.contas.first?.nome == "Lasanha" && (try? livro.ler().first?.nome) == "Lasanha", c.contas.first?.nome ?? "")
    try? FileManager.default.removeItem(at: arquivo)
}

func provaDaVersao() async {
    func release(_ tag: String, pre: Bool = false, resumo: String = "sha256:" + String(repeating: "a", count: 64)) -> Data {
        Data(#"{"tag_name":"\#(tag)","draft":false,"prerelease":\#(pre),"assets":[{"name":"Central-Muse-Mac.zip","digest":"\#(resumo)"}]}"#.utf8)
    }
    prova("versão maior é anunciada", Atualizador.ler(release("v1.10"), atual: "1.9")?.versao == "1.10")
    prova("mesma versão, anterior, prévia ou sem impressão digital não são",
          Atualizador.ler(release("v1.1"), atual: "1.1") == nil && Atualizador.ler(release("v1.0"), atual: "1.1") == nil
          && Atualizador.ler(release("v2.0", pre: true), atual: "1.1") == nil && Atualizador.ler(release("v2.0", resumo: "x"), atual: "1.1") == nil)
}

func provaDoMuse() async {
    let s = Sessao(id: UUID(), endereco: .muse, cofre: .nonPersistent())
    s.abrir()
    for _ in 0..<100 where s.situacao != .entrar { await espera(0.2); await s.ler() }
    prova("muse.ai abre no WebKit e é lido como 'Precisa entrar'", s.situacao == .entrar, "\(s.situacao) \(s.webView?.url?.absoluteString ?? "")")
    if let foto = try? await s.webView?.takeSnapshot(configuration: nil), let t = foto.tiffRepresentation {
        try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: pastaDasFotos.appending(path: "muse-publico.png"))
    }
}

func fotos() async {
    let arquivo = URL.temporaryDirectory.appending(path: "fotos-\(UUID()).json")
    let url = URL(string: "index.html?pedidos", relativeTo: base)!.absoluteURL
    let c = Central(livro: LivroDeContas(arquivo: arquivo), endereco: Endereco(inicio: url, hospedes: ["127.0.0.1"]), cofre: { _ in .nonPersistent() })
    let vazia = Central(livro: LivroDeContas(arquivo: arquivo), cofre: { _ in .nonPersistent() })
    let acompanhamento = Task { await c.acompanhar() }
    defer { acompanhamento.cancel() }
    await fotografar("vazio-claro", RaizView(central: vazia), NSSize(width: 1200, height: 780), escuro: false)
    for (i, n) in ["Ensaio A", "Ensaio B", "Ensaio C"].enumerated() { c.adicionar(nome: n, cor: Cor.allCases[i]) }
    let grande = NSSize(width: 1320, height: 840)
    for (nome, lugar, escuro) in [("mural-escuro", Lugar.mural, true), ("aprovacoes-escuro", .aprovacoes, true)] {
        c.lugar = lugar
        await fotografar(nome, RaizView(central: c), grande, escuro: escuro)
    }
    // Vai e volta entre telas na MESMA janela: a página precisa acompanhar.
    let pagina = c.sessoes[c.contas[0].id]!.webView!
    c.lugar = .mural
    await fotografar("agente-claro", RaizView(central: c), grande, escuro: false) {
        for _ in 0..<3 {
            c.lugar = .agente(c.contas[0].id); await espera(0.5)
            prova("página cheia na tela do agente", pagina.window is JanelaForaDaTela && pagina.frame.width > 900, "\(pagina.frame)")
            c.lugar = .aprovacoes; await espera(0.3)
            c.lugar = .mural; await espera(0.5)
            prova("página volta para a coluna do mural", pagina.window is JanelaForaDaTela && (300...400).contains(pagina.frame.width), "\(pagina.frame)")
        }
        c.lugar = .agente(c.contas[0].id); await espera(1)
    }
    c.lugar = .mural
    await fotografar("mural-claro", RaizView(central: c), grande, escuro: false)
    try? FileManager.default.removeItem(at: arquivo)
}

/// Contas reais, pelo mesmo código do app. Só lê: nada é digitado nem clicado.
/// Fotografa a tela de Aprovações, que mostra a barra lateral sem texto de conversa.
func contasReais() async {
    let c = Central()
    c.lugar = .aprovacoes
    for _ in 0..<60 {
        await espera(1)
        await c.lerTodas()
        if c.sessoes.values.allSatisfy({ $0.avatar != nil }) { break }
    }
    for conta in c.contas {
        let s = c.sessoes[conta.id]!
        await s.ler()
        let bytes = s.avatar.flatMap { try? Data(contentsOf: $0).count } ?? 0
        print("\(conta.nome): \(s.situacao.texto), avatar \(bytes) bytes, página \(await js(s, "return document.visibilityState"))")
    }
    await fotografar("real-barra", RaizView(central: c), NSSize(width: 1100, height: 620), escuro: true)
}

func provasDoAvatar() async {
    let pasta = URL.temporaryDirectory.appending(path: "avatares-\(UUID())")
    let url = URL(string: "index.html?avatar", relativeTo: base)!.absoluteURL
    let s = Sessao(id: UUID(), endereco: Endereco(inicio: url, hospedes: ["127.0.0.1"]), cofre: .nonPersistent(), avatares: pasta)
    s.abrir(); await pronta(s); await espera(0.3); await s.ler()
    func conteudo() -> String { s.avatar.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "nada" }
    prova("avatar da página é guardado", conteudo() == "avatar-de-ensaio-1", conteudo())
    let visivel = await js(s, "return document.visibilityState")
    prova("agente fora da tela continua desenhando a página", visivel == "visible", visivel)
    _ = await js(s, "trocarAvatar('avatar-de-ensaio-2'); return ''")
    await s.ler()
    let arquivos = (try? FileManager.default.contentsOfDirectory(atPath: pasta.path))?.count ?? 0
    prova("avatar troca quando a página troca, sem acumular", conteudo() == "avatar-de-ensaio-2" && arquivos == 1, "\(conteudo()) \(arquivos)")
    let outra = Sessao(id: s.id, endereco: .muse, cofre: .nonPersistent(), avatares: pasta)
    prova("avatar aparece já na abertura", outra.avatar?.lastPathComponent == s.avatar?.lastPathComponent)
    let cores = Cor.allCases + [Cor(rawValue: "#12AB9F")]
    let volta = try? JSONDecoder().decode([Cor].self, from: JSONEncoder().encode(cores))
    let antigas = try? JSONDecoder().decode([Cor].self, from: Data(#"["azul","verde","laranja","rosa","ciano","amarelo","vermelho","grafite"]"#.utf8))
    prova("24 cores e cor própria voltam do disco; as antigas continuam", Cor.allCases.count == 24 && volta == cores && antigas?.allSatisfy { $0.rotulo != "Cor própria" } == true)
    let janela = JanelaForaDaTela(contentRect: NSRect(x: -30000, y: -30000, width: 500, height: 600), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    janela.isReleasedWhenClosed = false; janela.alphaValue = 0
    janela.contentView = NSHostingView(rootView: PaginaWeb(webView: s.webView!, sessao: s))
    janela.orderFrontRegardless(); janela.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    await espera(0.8)
    prova("janela aberta recebe a página", s.webView?.window === janela)
    janela.close(); await espera(0.8)
    let fechada = await js(s, "return document.visibilityState")
    prova("janela fechada: página vai para os bastidores e segue visível", s.webView?.window is Bastidor && fechada == "visible", fechada)
    janela.orderFrontRegardless(); janela.setFrameOrigin(NSPoint(x: -30000, y: -30000))
    await espera(0.3); s.acomodar()
    prova("janela reaberta recebe a página de volta", s.webView?.window === janela)
    janela.orderOut(nil); janela.contentView = nil
    s.apagarAvatar(); s.pausar()
    prova("remover apaga o avatar", ((try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []).isEmpty)
    try? FileManager.default.removeItem(at: pasta)
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task {
    if argumentos.contains("--fotos") {
        await fotos()
    } else if argumentos.contains("--reais") {
        await contasReais()
    } else if argumentos.contains("--pacote") {
        // Rodando de dentro de uma cópia do .app: confere a ponte embutida e as regras de rede do pacote.
        prova("ponte.js está no pacote", Bundle.main.url(forResource: "ponte", withExtension: "js") != nil)
        await provaDoMuse()
    } else {
        // Independentes entre si: rodam juntas.
        let grupos = [Task { await provasDeMensagem() }, Task { await provasDePedido() }, Task { await provasDeCofre() },
                      Task { await provasDaCentral() }, Task { await provaDoMuse() }, Task { await provasDoAvatar() }, Task { await provasDoNome() }, Task { await provaDaVersao() }]
        for g in grupos { await g.value }
        await espera(1)
        for id in Limpeza.cofres { try? await WKWebsiteDataStore.remove(forIdentifier: id) }
        print("\(total - falhas) de \(total) provas passaram")
    }
    exit(falhas == 0 ? 0 : 1)
}
app.run()
