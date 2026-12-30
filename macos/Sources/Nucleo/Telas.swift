import AVFoundation
import SwiftUI
import WebKit

// MARK: - Raiz

public struct RaizView: View {
    @Bindable var central: Central
    @State private var editando: Conta?
    @State private var removendo: Conta?

    public init(central: Central) { self.central = central }

    public var body: some View {
        NavigationSplitView {
            BarraLateral(central: central, editando: $editando, removendo: $removendo)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 340)
        } detail: {
            detalhe
        }
        .sheet(isPresented: $central.adicionando) {
            FichaDaConta(titulo: "Adicionar agente", acao: "Continuar", corInicial: proximaCor) { central.adicionar(nome: $0, cor: $1) }
        }
        .sheet(item: $editando) { conta in
            FichaDaConta(titulo: "Editar agente", acao: "Salvar", nome: conta.nome, corInicial: conta.cor) { nome, cor in
                central.editar(conta.id) { $0.nome = nome; $0.cor = cor }
            }
        }
        .confirmationDialog("Remover \(removendo?.nome ?? "")?", isPresented: .constant(removendo != nil), presenting: removendo) { conta in
            Button("Remover agente", role: .destructive) {
                removendo = nil
                Task { await central.remover(conta.id) }
            }
            Button("Cancelar", role: .cancel) { removendo = nil }
        } message: { _ in
            Text("O login guardado neste Mac será apagado. A conta na Meta não muda.")
        }
        .alert("Central Muse", isPresented: .init(get: { central.aviso != nil }, set: { if !$0 { central.aviso = nil } })) {
            Button("OK") {}
        } message: {
            Text(central.aviso ?? "")
        }
    }

    private var proximaCor: Cor {
        Cor.allCases.first { c in !central.contas.contains { $0.cor == c } } ?? Cor.allCases[central.contas.count % Cor.allCases.count]
    }

    @ViewBuilder private var detalhe: some View {
        if central.contas.isEmpty {
            BoasVindas { central.adicionando = true }
        } else {
            switch central.lugar {
            case .agente(let id):
                if let conta = central.contas.first(where: { $0.id == id }), let s = central.sessoes[id] {
                    AgenteView(central: central, conta: conta, sessao: s, editando: $editando, removendo: $removendo).id(id)
                }
            case .aprovacoes: AprovacoesView(central: central)
            case .mural, nil: MuralView(central: central)
            }
        }
    }
}

// MARK: - Barra lateral

struct BarraLateral: View {
    @Bindable var central: Central
    @Binding var editando: Conta?
    @Binding var removendo: Conta?

    var body: some View {
        List(selection: $central.lugar) {
            Section {
                Label("Todos os agentes", systemImage: "rectangle.split.3x1").tag(Lugar.mural)
                Label("Aprovações", systemImage: "checkmark.seal")
                    .badge(central.pendencias.count)
                    .tag(Lugar.aprovacoes)
            }
            Section("Agentes") {
                ForEach(central.contas) { conta in
                    LinhaDoAgente(conta: conta, sessao: central.sessoes[conta.id])
                        .tag(Lugar.agente(conta.id))
                        .contextMenu {
                            Button("Editar…") { editando = conta }
                            Button(conta.pausada ? "Retomar" : "Pausar") { central.editar(conta.id) { $0.pausada.toggle() } }
                            Divider()
                            Button("Remover…", role: .destructive) { removendo = conta }
                        }
                }
                .onMove { central.mover(de: $0, para: $1) }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            Button { central.adicionando = true } label: {
                Label("Adicionar agente", systemImage: "plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .padding(12)
        }
    }
}

struct LinhaDoAgente: View {
    let conta: Conta
    let sessao: Sessao?

    var body: some View {
        HStack(spacing: 10) {
            Avatar(conta: conta, situacao: sessao?.situacao ?? .pausada, lado: 42, midia: sessao?.avatar)
            VStack(alignment: .leading, spacing: 1) {
                Text(conta.nome).lineLimit(1)
                Text(sessao?.situacao.texto ?? "")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 4)
            if let n = sessao?.pedidos.count, n > 0 {
                Text(n, format: .number)
                    .font(.caption.bold().monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(.orange, in: .capsule).foregroundStyle(.black)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .accessibilityLabel("\(n) pedidos de aprovação")
            }
        }
        .padding(.vertical, 4)
        .animation(.snappy(duration: 0.25), value: sessao?.pedidos.count)
        .animation(.easeOut(duration: 0.2), value: sessao?.situacao)
    }
}

struct Avatar: View {
    let conta: Conta
    let situacao: Situacao
    var lado: CGFloat = 32
    /// O avatar do Muse. Sem ele, ficam as iniciais sobre a cor.
    var midia: URL?
    @Environment(\.accessibilityReduceMotion) private var menosMovimento

    var body: some View {
        ZStack {
            Circle().fill(conta.cor.tinta.gradient)
            Text(conta.iniciais).font(.system(size: lado * 0.38, weight: .semibold, design: .rounded)).foregroundStyle(.white)
            if let midia {
                VideoEmLoop(arquivo: midia, tocando: !menosMovimento && situacao != .pausada)
                    .id(midia)
                    .clipShape(Circle())
                    .padding(max(2, lado * 0.075))
                    .transition(.opacity)
            }
        }
        .frame(width: lado, height: lado)
        .animation(.easeOut(duration: 0.3), value: midia)
        .saturation(situacao == .pausada ? 0 : 1)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: situacao == .trabalhando ? "ellipsis.circle.fill" : "circle.fill")
                .symbolEffect(.pulse, isActive: situacao == .trabalhando && !menosMovimento)
                .font(.system(size: lado * 0.27))
                .foregroundStyle(situacao.cor)
                .background(.background, in: Circle().inset(by: -1.5))
                .offset(x: 2, y: 2)
        }
        .accessibilityHidden(true)
    }
}

struct VideoEmLoop: NSViewRepresentable {
    let arquivo: URL
    let tocando: Bool

    final class Tela: NSView {
        let tocador = AVQueuePlayer()
        private var repetidor: AVPlayerLooper?
        private let camada: AVPlayerLayer

        init(arquivo: URL) {
            camada = AVPlayerLayer(player: tocador)
            super.init(frame: .zero)
            tocador.isMuted = true
            tocador.preventsDisplaySleepDuringVideoPlayback = false
            tocador.allowsExternalPlayback = false
            repetidor = AVPlayerLooper(player: tocador, templateItem: AVPlayerItem(url: arquivo))
            camada.videoGravity = .resizeAspectFill
            layer = camada
            wantsLayer = true
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        // O clique é da linha da lista, não do vídeo.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Tela { Tela(arquivo: arquivo) }
    func updateNSView(_ tela: Tela, context: Context) { tocando ? tela.tocador.play() : tela.tocador.pause() }
    static func dismantleNSView(_ tela: Tela, coordinator: ()) { tela.tocador.pause() }
}

// MARK: - Boas-vindas

struct BoasVindas: View {
    let adicionar: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            HStack(spacing: -18) {
                ForEach([Cor.azul, .laranja, .verde], id: \.self) { c in
                    Circle().fill(c.tinta.gradient).frame(width: 76, height: 76)
                        .overlay(Circle().strokeBorder(.background, lineWidth: 4))
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text("Seus agentes, uma janela só").font(.largeTitle.bold())
                Text("Adicione uma conta do Muse por agente. Cada uma fica com o próprio login, separada das outras.")
                    .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
            }
            Button("Adicionar agente", action: adicionar)
                .buttonStyle(.glassProminent).controlSize(.extraLarge).keyboardShortcut(.defaultAction)
            Text("App não oficial. A Meta não oferece API para o Muse, e os termos dela restringem automação e pedem uma conta por pessoa.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FichaDaConta: View {
    let titulo: String
    let acao: String
    @State var nome = ""
    @State private var cor: Cor
    let salvar: (String, Cor) -> Void
    @Environment(\.dismiss) private var fechar

    init(titulo: String, acao: String, nome: String = "", corInicial: Cor, salvar: @escaping (String, Cor) -> Void) {
        self.titulo = titulo
        self.acao = acao
        self.salvar = salvar
        _nome = State(initialValue: nome)
        _cor = State(initialValue: corInicial)
    }

    private var limpo: String { nome.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 20) {
            Avatar(conta: Conta(nome: limpo, cor: cor), situacao: .pronto, lado: 64).animation(.snappy, value: cor)
            Text(titulo).font(.title2.bold())
            TextField("Nome do agente", text: $nome).textFieldStyle(.roundedBorder).controlSize(.large)
            EscolhaDeCor(cor: $cor)
            if acao == "Continuar" {
                Text("Em seguida você entra na página oficial do Muse. Este app não vê nem guarda sua senha.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            HStack {
                Button("Cancelar", role: .cancel) { fechar() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(acao) { salvar(limpo, cor); fechar() }.keyboardShortcut(.defaultAction).disabled(limpo.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 380)
    }
}

/// Paleta pronta mais uma cor livre, pelo seletor do sistema.
struct EscolhaDeCor: View {
    @Binding var cor: Cor

    var body: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 8), count: 8), spacing: 8) {
                ForEach(Cor.allCases, id: \.self) { c in
                    Button { cor = c } label: {
                        Circle().fill(c.tinta.gradient).frame(width: 26, height: 26)
                            .overlay { if c == cor { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white).shadow(radius: 1) } }
                    }
                    .buttonStyle(.plain).help(c.rotulo).accessibilityLabel(c.rotulo).accessibilityAddTraits(c == cor ? .isSelected : [])
                }
            }
            ColorPicker(selection: .init(get: { cor.tinta }, set: { if let nova = Cor($0) { cor = nova } }), supportsOpacity: false) {
                Text(cor.livre ? "Cor própria \(cor.rawValue)" : "Outra cor").font(.callout)
            }
        }
    }
}

// MARK: - Página oficial

struct PaginaWeb: NSViewRepresentable {
    let webView: WKWebView
    var sessao: Sessao?

    final class Palco: NSView {
        weak var sessao: Sessao?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let central = NotificationCenter.default
            central.removeObserver(self)
            if let window {
                for aviso in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                              NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification] {
                    central.addObserver(self, selector: #selector(revisar), name: aviso, object: window)
                }
                sessao?.registrar(self)
            } else {
                sessao?.retirar(self)
            }
            revisar()
        }

        // No próximo ciclo: no aviso de fechar, a janela ainda se diz visível.
        @objc private func revisar() { Task { [weak self] in self?.sessao?.acomodar() } }
    }

    func makeNSView(context: Context) -> Palco { Palco() }

    func updateNSView(_ palco: Palco, context: Context) {
        if let sessao {
            palco.sessao = sessao
            if palco.window != nil { sessao.registrar(palco) }
            sessao.acomodar()
        } else if webView.superview !== palco {
            webView.frame = palco.bounds
            webView.autoresizingMask = [.width, .height]
            palco.addSubview(webView)
        }
    }

    static func dismantleNSView(_ palco: Palco, coordinator: ()) {
        NotificationCenter.default.removeObserver(palco)
        palco.sessao?.retirar(palco)
        palco.sessao?.acomodar()
    }
}

struct PaginaDaSessao: View {
    let central: Central
    let conta: Conta
    @Bindable var sessao: Sessao

    var body: some View {
        ZStack {
            if let pagina = sessao.webView { PaginaWeb(webView: pagina, sessao: sessao).id(ObjectIdentifier(pagina)) }
            switch sessao.situacao {
            case .falha(let motivo):
                ContentUnavailableView {
                    Label("Sem conexão com o Muse", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(motivo)
                } actions: {
                    Button("Tentar de novo") { sessao.irParaInicio() }.buttonStyle(.glassProminent)
                }
                .background(.background)
            case .pausada:
                ContentUnavailableView {
                    Label("Agente pausado neste Mac", systemImage: "moon.zzz")
                } description: {
                    Text("A página está fechada para poupar memória. O login continua guardado.")
                } actions: {
                    Button("Retomar") { central.editar(conta.id) { $0.pausada = false } }.buttonStyle(.glassProminent)
                }
            default: EmptyView()
            }
        }
        .sheet(isPresented: .init(get: { sessao.janelaExtra != nil }, set: { if !$0 { sessao.janelaExtra = nil } })) {
            VStack(spacing: 0) {
                HStack {
                    Text(sessao.janelaExtra?.url?.host() ?? "Janela da página").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Fechar") { sessao.janelaExtra = nil }.keyboardShortcut(.cancelAction)
                }
                .padding(12)
                if let extra = sessao.janelaExtra { PaginaWeb(webView: extra).frame(width: 520, height: 640) }
            }
        }
    }
}

struct AgenteView: View {
    let central: Central
    let conta: Conta
    let sessao: Sessao
    @Binding var editando: Conta?
    @Binding var removendo: Conta?
    @State private var copiado = false

    var body: some View {
        PaginaDaSessao(central: central, conta: conta, sessao: sessao)
            .navigationTitle(conta.nome)
            .navigationSubtitle(sessao.situacao.texto)
            .toolbar {
                ToolbarItemGroup {
                    Button("Início", systemImage: "house") { sessao.irParaInicio() }.help("Voltar à página inicial do Muse")
                    Button("Recarregar", systemImage: "arrow.clockwise") { sessao.recarregar() }.help("Recarregar (⌘R)")
                    Menu("Mais", systemImage: "ellipsis") {
                        Button("Editar…") { editando = conta }
                        Button(conta.pausada ? "Retomar" : "Pausar") { central.editar(conta.id) { $0.pausada.toggle() } }
                        Button("Copiar diagnóstico da página") {
                            Task {
                                let texto = await sessao.diagnostico()
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(texto, forType: .string)
                                copiado = true
                            }
                        }
                        Divider()
                        Button("Remover…", role: .destructive) { removendo = conta }
                    }
                }
            }
            .alert("Diagnóstico copiado", isPresented: $copiado) { Button("OK") {} } message: {
                Text("Traz a estrutura da página, sem o texto das conversas. Cole onde for pedir um ajuste.")
            }
    }
}

// MARK: - Todos os agentes

struct MuralView: View {
    @Bindable var central: Central

    var body: some View {
        GeometryReader { geo in
            let n = CGFloat(max(central.contas.count, 1)), vao: CGFloat = 14
            let largura = max(330, (geo.size.width - vao * (n + 1)) / n)
            ScrollView(.horizontal) {
                LazyHStack(spacing: vao) {
                    ForEach(central.contas) { conta in
                        if let s = central.sessoes[conta.id] {
                            Coluna(central: central, conta: conta, sessao: s).frame(width: largura)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(vao)
            }
            .scrollTargetBehavior(.viewAligned)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { BarraDeDisparo(central: central).padding([.horizontal, .bottom], 14) }
        .navigationTitle("Todos os agentes")
        .navigationSubtitle(central.contas.count == 1 ? "1 agente" : "\(central.contas.count) agentes")
    }
}

struct Coluna: View {
    let central: Central
    let conta: Conta
    let sessao: Sessao

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Avatar(conta: conta, situacao: sessao.situacao, lado: 34, midia: sessao.avatar)
                VStack(alignment: .leading, spacing: 0) {
                    Text(conta.nome).font(.headline).lineLimit(1)
                    Text(sessao.situacao.texto).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("Abrir só este agente", systemImage: "arrow.up.left.and.arrow.down.right") { central.lugar = .agente(conta.id) }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Abrir só este agente")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            PaginaDaSessao(central: central, conta: conta, sessao: sessao).frame(maxHeight: .infinity)
        }
        .background(.background.secondary)
        .clipShape(.rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(sessao.pedidos.isEmpty ? AnyShapeStyle(.separator) : AnyShapeStyle(.orange), lineWidth: sessao.pedidos.isEmpty ? 1 : 2)
        }
        .animation(.easeOut(duration: 0.25), value: sessao.pedidos.isEmpty)
    }
}

struct BarraDeDisparo: View {
    @Bindable var central: Central
    @State private var texto = ""
    @FocusState private var focado: Bool

    private var alvos: Int { central.destinatarios.count }
    private var pode: Bool { !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && alvos > 0 && !central.disparando }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(central.contas.filter { !$0.pausada }) { conta in ficha(conta) }
                }
            }
            .scrollIndicators(.hidden)
            HStack(alignment: .bottom, spacing: 10) {
                TextField(alvos == 0 ? "Escolha ao menos um agente" : "Mensagem para \(alvos == 1 ? "1 agente" : "\(alvos) agentes")", text: $texto, axis: .vertical)
                    .textFieldStyle(.plain).font(.title3).lineLimit(1...8).focused($focado).padding(.vertical, 5)
                Menu {
                    Button("Só preencher, sem enviar") { mandar(apertar: false) }
                } label: {
                    Label("Enviar", systemImage: "arrow.up")
                } primaryAction: {
                    mandar(apertar: true)
                }
                .menuStyle(.button).buttonStyle(.glassProminent).controlSize(.large).fixedSize()
                .disabled(!pode)
                .help("Enviar (⌘↩)")
                .background {
                    Button("") { mandar(apertar: true) }.keyboardShortcut(.return, modifiers: .command).disabled(!pode).hidden()
                }
            }
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .frame(maxWidth: 860)
        .frame(maxWidth: .infinity)
        .onChange(of: central.focoNaMensagem, initial: true) { if central.focoNaMensagem > 0 { focado = true } }
    }

    private func ficha(_ conta: Conta) -> some View {
        let dentro = !central.foraDoDisparo.contains(conta.id)
        let entrega = central.entregas[conta.id]
        return Button {
            if dentro { central.foraDoDisparo.insert(conta.id) } else { central.foraDoDisparo.remove(conta.id) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icone(entrega, dentro)).foregroundStyle(tinta(entrega, conta, dentro)).contentTransition(.symbolEffect(.replace))
                Text(conta.nome)
                if let entrega { Text(entrega.texto).foregroundStyle(.secondary) }
            }
            .font(.callout)
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(dentro ? AnyShapeStyle(conta.cor.tinta.opacity(0.18)) : AnyShapeStyle(.quaternary.opacity(0.5)), in: .capsule)
            .opacity(dentro ? 1 : 0.65)
        }
        .buttonStyle(.plain)
        .disabled(central.disparando)
        .accessibilityAddTraits(dentro ? .isSelected : [])
        .animation(.snappy(duration: 0.22), value: entrega)
        .animation(.snappy(duration: 0.18), value: dentro)
    }

    private func icone(_ e: Entrega?, _ dentro: Bool) -> String {
        switch e {
        case .enviando: "ellipsis.circle"
        case .enviado: "checkmark.circle.fill"
        case .preenchido: "pencil.circle.fill"
        case .incerto: "questionmark.circle.fill"
        case .naoEnviado: "exclamationmark.triangle.fill"
        case nil: dentro ? "checkmark.circle.fill" : "circle"
        }
    }

    private func tinta(_ e: Entrega?, _ conta: Conta, _ dentro: Bool) -> Color {
        switch e {
        case .enviado: .green
        case .incerto, .naoEnviado: .orange
        case .preenchido, .enviando: .secondary
        case nil: dentro ? conta.cor.tinta : .secondary
        }
    }

    private func mandar(apertar: Bool) {
        guard pode else { return }
        let mensagem = texto
        Task {
            await central.disparar(mensagem, apertar: apertar)
            // Só limpa se todos receberam; senão a pessoa perderia o texto.
            if central.entregas.values.allSatisfy({ $0 == .enviado || $0 == .preenchido }), texto == mensagem { texto = "" }
            try? await Task.sleep(for: .seconds(8))
            if !central.disparando, central.entregas.values.allSatisfy({ $0 == .enviado }) { central.limparEntregas() }
        }
    }
}

// MARK: - Aprovações

struct AprovacoesView: View {
    let central: Central

    var body: some View {
        let lista = central.pendencias
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(lista) { CartaoDoPedido(central: central, item: $0).transition(.scale(scale: 0.96).combined(with: .opacity)) }
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .animation(.snappy(duration: 0.28), value: lista.map(\.id))
        }
        .overlay {
            if lista.isEmpty {
                let cegos = central.contas.filter { ![.pronto, .trabalhando].contains(central.sessoes[$0.id]?.situacao) }
                ContentUnavailableView {
                    Label("Nenhum pedido encontrado", systemImage: "checkmark.seal")
                } description: {
                    Text(cegos.isEmpty
                         ? "Li a conversa aberta de cada agente. Pedidos em outras conversas do Muse não aparecem aqui."
                         : "Não consigo ler agora: \(cegos.map(\.nome).formatted(.list(type: .and).locale(Locale(identifier: "pt_BR")))). Abra o agente para conferir.")
                }
            }
        }
        .navigationTitle("Aprovações")
        .navigationSubtitle(lista.isEmpty ? "" : lista.count == 1 ? "1 pedido" : "\(lista.count) pedidos")
    }
}

struct CartaoDoPedido: View {
    let central: Central
    let item: Pendencia
    @State private var ocupado = false
    @State private var erro: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Avatar(conta: item.conta, situacao: item.sessao.situacao, lado: 34, midia: item.sessao.avatar)
                Text(item.conta.nome).font(.headline)
                Spacer()
                Text(item.desde, style: .relative).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.pedido.titulo).font(.title3.weight(.semibold))
                if !item.pedido.texto.isEmpty { Text(item.pedido.texto).foregroundStyle(.secondary) }
                if item.pedido.cortado { Text("O texto continua na conversa.").font(.callout).foregroundStyle(.orange) }
            }
            .textSelection(.enabled)
            if let erro { Label(erro, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange) }
            HStack(spacing: 8) {
                Button("Ver na conversa") { central.lugar = .agente(item.conta.id) }.buttonStyle(.borderless)
                Spacer()
                if item.pedido.ambiguo {
                    Text("Há pedidos iguais. Responda na conversa.").font(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(item.pedido.opcoes.filter { !$0.aprova }) { botao($0).buttonStyle(.glass) }
                    ForEach(item.pedido.opcoes.filter { $0.aprova && $0.sempre }) { botao($0).buttonStyle(.glass) }
                    ForEach(item.pedido.opcoes.filter { $0.aprova && !$0.sempre }) { botao($0).buttonStyle(.glassProminent) }
                }
            }
            .controlSize(.large)
            .disabled(ocupado)
        }
        .padding(18)
        .background(.background.secondary, in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.separator) }
    }

    private func botao(_ opcao: Opcao) -> some View {
        Button(opcao.rotulo) {
            ocupado = true
            Task {
                erro = await item.sessao.decidir(item.pedido, opcao)
                ocupado = false
            }
        }
        .disabled(!opcao.ligado)
    }
}

// MARK: - Ajustes

public struct AjustesView: View {
    @AppStorage(Ajustes.chaveLeitura) private var leitura = true
    @AppStorage(Ajustes.chaveAvisos) private var avisos = true

    public init() {}

    public var body: some View {
        Form {
            Section {
                Toggle("Ler status e pedidos de aprovação", isOn: $leitura)
                Toggle("Avisar quando um agente pedir aprovação", isOn: $avisos).disabled(!leitura)
            } footer: {
                Text("A leitura olha só a página aberta de cada agente, neste Mac. Desligada, o app vira um painel com as páginas oficiais lado a lado.")
            }
            Section("Limites") {
                Text("App não oficial. Os termos da Meta restringem acesso automatizado e pedem uma conta por pessoa. O uso com várias contas é por sua conta e risco.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
