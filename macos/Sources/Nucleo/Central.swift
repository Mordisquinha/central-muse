import AppKit
import Observation
import UserNotifications
import WebKit

public enum Lugar: Hashable {
    case mural, aprovacoes, agente(UUID)
}

public struct Pendencia: Identifiable {
    public let sessao: Sessao
    public let conta: Conta
    public let pedido: Pedido
    public let desde: Date
    public var id: String { "\(conta.id)-\(pedido.id)" }
}

@Observable
public final class Central {
    public private(set) var contas: [Conta] = []
    public private(set) var sessoes: [UUID: Sessao] = [:]
    public private(set) var entregas: [UUID: Entrega] = [:]
    public private(set) var disparando = false
    public var lugar: Lugar? = .mural
    public var foraDoDisparo: Set<UUID> = []
    public var aviso: String?
    public var focoNaMensagem = 0

    @ObservationIgnored private let livro: LivroDeContas
    @ObservationIgnored private let endereco: Endereco
    @ObservationIgnored private let cofre: (UUID) -> WKWebsiteDataStore
    @ObservationIgnored private let avatares: URL
    @ObservationIgnored private var avisados: Set<String> = []
    @ObservationIgnored private var podeGravar = true

    public init(livro: LivroDeContas = .padrao, endereco: Endereco = .muse,
                cofre: @escaping (UUID) -> WKWebsiteDataStore = { WKWebsiteDataStore(forIdentifier: $0) },
                avatares: URL = Sessao.pastaPadraoDeAvatares) {
        self.avatares = avatares
        self.livro = livro
        self.endereco = endereco
        self.cofre = cofre
        do {
            contas = try livro.ler()
        } catch {
            // Arquivo ilegível: não sobrescrever, para não perder a lista.
            podeGravar = false
            aviso = "Não consegui ler a lista de contas. Nada será sobrescrito."
        }
        contas.forEach(ligar)
    }

    private func ligar(_ conta: Conta) {
        let s = Sessao(id: conta.id, endereco: endereco, cofre: cofre(conta.id), avatares: avatares)
        sessoes[conta.id] = s
        conta.pausada ? s.pausar() : s.abrir()
    }

    // MARK: Contas

    /// Um toque: entra um agente com a próxima cor livre e abre o login. O nome vem do Muse depois.
    public func adicionarAgente() {
        let cor = Cor.allCases.first { c in !contas.contains { $0.cor == c } } ?? Cor.allCases[contas.count % Cor.allCases.count]
        adicionar(cor: cor)
    }

    public func adicionar(nome: String = Conta.semNome, cor: Cor) {
        let conta = Conta(nome: nome, cor: cor)
        contas.append(conta)
        ligar(conta)
        gravar()
        lugar = .agente(conta.id)
        pedirPermissaoDeAviso()
    }

    public func editar(_ id: UUID, _ mudanca: (inout Conta) -> Void) {
        guard let i = contas.firstIndex(where: { $0.id == id }) else { return }
        let antes = contas[i].pausada
        mudanca(&contas[i])
        if antes != contas[i].pausada { contas[i].pausada ? sessoes[id]?.pausar() : sessoes[id]?.abrir() }
        gravar()
    }

    public func adotarNomes() {
        var mudou = false
        for i in contas.indices {
            guard let nome = sessoes[contas[i].id]?.nomeNoMuse, nome != contas[i].nome else { continue }
            contas[i].nome = nome
            mudou = true
        }
        if mudou { gravar() }
    }

    public func mover(de origem: IndexSet, para destino: Int) {
        contas.move(fromOffsets: origem, toOffset: destino)
        gravar()
    }

    /// Tira a conta do app e apaga o login guardado neste Mac. Não mexe na conta na Meta.
    public func remover(_ id: UUID) async {
        sessoes[id]?.pausar()
        sessoes[id]?.apagarAvatar()
        sessoes[id] = nil
        contas.removeAll { $0.id == id }
        foraDoDisparo.remove(id)
        entregas[id] = nil
        if lugar == .agente(id) { lugar = .mural }
        gravar()
        // O WebKit só libera o cofre depois que a página morre.
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(400))
            if (try? await WKWebsiteDataStore.remove(forIdentifier: id)) != nil { return }
        }
        aviso = "A conta saiu da lista, mas o login guardado não pôde ser apagado agora."
    }

    private func gravar() {
        guard podeGravar else { return }
        do { try livro.gravar(contas) } catch { aviso = "Não consegui salvar a lista de contas: \(error.localizedDescription)" }
    }

    // MARK: Leitura

    public var pendencias: [Pendencia] {
        contas.flatMap { conta -> [Pendencia] in
            guard let s = sessoes[conta.id] else { return [] }
            return s.pedidos.map { Pendencia(sessao: s, conta: conta, pedido: $0, desde: s.vistoEm[$0.id] ?? .now) }
        }.sorted { $0.desde < $1.desde }
    }

    public func acompanhar() async {
        let atividade = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Acompanhar agentes")
        defer { ProcessInfo.processInfo.endActivity(atividade) }
        while !Task.isCancelled {
            sessoes.values.forEach { $0.acomodar() }
            if Ajustes.leitura {
                await lerTodas()
                adotarNomes()
                avisarNovos()
            } else {
                sessoes.values.forEach { $0.esquecerLeitura() }
            }
            NSApp?.dockTile.badgeLabel = pendencias.isEmpty ? nil : String(pendencias.count)
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    public func lerTodas() async {
        // Cada página é lida por conta própria: uma travada não segura as outras.
        for s in sessoes.values { Task { await s.ler() } }
        try? await Task.sleep(for: .milliseconds(300))
    }

    // MARK: Disparo

    public var destinatarios: [Conta] {
        contas.filter { !foraDoDisparo.contains($0.id) && !$0.pausada }
    }

    public func disparar(_ texto: String, apertar: Bool) async {
        let alvos = destinatarios
        guard !disparando, !alvos.isEmpty, !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        disparando = true
        entregas = Dictionary(uniqueKeysWithValues: alvos.map { ($0.id, .enviando) })
        let entregasEmCurso = alvos.compactMap { conta in
            sessoes[conta.id].map { s in Task { entregas[conta.id] = await s.entregar(texto, apertar: apertar) } }
        }
        for e in entregasEmCurso { await e.value }
        disparando = false
    }

    public func limparEntregas() { entregas = [:] }

    // MARK: Avisos do sistema

    private var temPacote: Bool { Bundle.main.bundleIdentifier != nil }

    private func pedirPermissaoDeAviso() {
        guard temPacote else { return }
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    private func avisarNovos() {
        let atuais = pendencias
        let novos = atuais.filter { !avisados.contains($0.id) }
        avisados = Set(atuais.map(\.id))
        guard temPacote, Ajustes.avisos, !NSApp.isActive else { return }
        for p in novos {
            let c = UNMutableNotificationContent()
            c.title = "\(p.conta.nome) pede sua aprovação"
            c.body = p.pedido.titulo
            c.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: p.id, content: c, trigger: nil))
        }
    }
}

public enum Ajustes {
    public static let chaveLeitura = "leitura", chaveAvisos = "avisos"
    static var leitura: Bool { UserDefaults.standard.object(forKey: chaveLeitura) as? Bool ?? true }
    static var avisos: Bool { UserDefaults.standard.object(forKey: chaveAvisos) as? Bool ?? true }
}
