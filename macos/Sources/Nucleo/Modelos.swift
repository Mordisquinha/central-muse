import Foundation
import AppKit
import SwiftUI

/// Uma conta do Muse. Guarda só apelido e cor: o login fica no cofre web isolado da conta.
public nonisolated struct Conta: Codable, Identifiable, Hashable, Sendable {
    /// Até o Muse dizer o nome do agente.
    public static let semNome = "Novo agente"

    public let id: UUID
    public var nome: String
    public var cor: Cor
    public var pausada: Bool

    public init(id: UUID = UUID(), nome: String, cor: Cor, pausada: Bool = false) {
        self.id = id
        self.nome = nome
        self.cor = cor
        self.pausada = pausada
    }

    public var iniciais: String {
        let partes = nome.split(separator: " ").prefix(2).compactMap(\.first)
        return partes.isEmpty ? "?" : String(partes).uppercased()
    }
}

/// Cor de um agente: um nome da paleta ou qualquer cor livre em "#RRGGBB".
public nonisolated struct Cor: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let azul = Cor(rawValue: "azul"), verde = Cor(rawValue: "verde"), laranja = Cor(rawValue: "laranja")

    /// Os oito primeiros nomes já estão gravados em contas existentes: não renomear.
    private static let tabela: [(nome: String, rotulo: String, tinta: Color)] = [
        ("azul", "Azul", .blue), ("verde", "Verde", .green), ("laranja", "Laranja", .orange), ("rosa", "Rosa", .pink),
        ("ciano", "Ciano", .cyan), ("amarelo", "Amarelo", .yellow), ("vermelho", "Vermelho", .red), ("grafite", "Grafite", .gray),
        ("roxo", "Roxo", .purple), ("indigo", "Índigo", .indigo), ("menta", "Menta", .mint), ("petroleo", "Petróleo", .teal),
        ("marrom", "Marrom", .brown), ("coral", "Coral", hex(0xFF6F61)), ("lima", "Lima", hex(0x9BC53D)), ("oliva", "Oliva", hex(0x7A8B3A)),
        ("vinho", "Vinho", hex(0x8E2344)), ("magenta", "Magenta", hex(0xD81B9A)), ("lavanda", "Lavanda", hex(0x9D8DF1)), ("ceu", "Céu", hex(0x6CB8F0)),
        ("marinho", "Marinho", hex(0x24477F)), ("floresta", "Floresta", hex(0x1F6B45)), ("dourado", "Dourado", hex(0xC2922E)), ("areia", "Areia", hex(0xBFA27A)),
    ]

    public static let allCases = tabela.map { Cor(rawValue: $0.nome) }

    public var rotulo: String { Self.tabela.first { $0.nome == rawValue }?.rotulo ?? "Cor própria" }
    public var livre: Bool { rawValue.hasPrefix("#") }

    public var tinta: Color {
        if let c = Self.tabela.first(where: { $0.nome == rawValue }) { return c.tinta }
        guard livre, let n = UInt32(rawValue.dropFirst(), radix: 16) else { return .gray }
        return Self.hex(n)
    }

    private static func hex(_ n: UInt32) -> Color {
        Color(.sRGB, red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }

    public init?(_ cor: Color) {
        guard let c = NSColor(cor).usingColorSpace(.sRGB) else { return nil }
        let n = [c.redComponent, c.greenComponent, c.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        self.init(rawValue: String(format: "#%02X%02X%02X", n[0], n[1], n[2]))
    }
}

public nonisolated enum Situacao: Equatable, Sendable {
    case carregando, entrar, pronto, trabalhando, desconhecida, foraDoMuse, pausada
    case falha(String)

    public var texto: String {
        switch self {
        case .carregando: "Abrindo"
        case .entrar: "Precisa entrar"
        case .pronto: "Pronto"
        case .trabalhando: "Trabalhando"
        case .desconhecida: "Conversa não reconhecida"
        case .foraDoMuse: "Em página de login ou externa"
        case .pausada: "Pausado"
        case .falha: "Sem conexão"
        }
    }

    public var cor: Color {
        switch self {
        case .pronto: .green
        case .trabalhando: .blue
        case .entrar, .foraDoMuse, .desconhecida: .orange
        case .falha: .red
        case .carregando, .pausada: .secondary
        }
    }
}

public nonisolated struct Opcao: Codable, Hashable, Identifiable, Sendable {
    public let rotulo: String
    public let tipo: String
    public let sempre: Bool
    public let ligado: Bool
    public var id: String { rotulo }
    public var aprova: Bool { tipo == "aprovar" }
}

public nonisolated struct Pedido: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let titulo: String
    public let texto: String
    public let cortado: Bool
    public let ambiguo: Bool
    public let opcoes: [Opcao]
}

nonisolated struct Leitura: Codable, Sendable {
    let situacao: String
    let rascunho: Bool
    let pedidos: [Pedido]
    let avatar: String?
    let nome: String?
}

public nonisolated enum Entrega: Equatable, Sendable {
    case enviando, enviado, preenchido
    case incerto(String)
    case naoEnviado(String)

    public var texto: String {
        switch self {
        case .enviando: "Enviando"
        case .enviado: "Enviado"
        case .preenchido: "Texto no campo, falta enviar"
        case .incerto(let m), .naoEnviado(let m): m
        }
    }
}

/// Onde a ponte pode agir. Fora daqui (login, sites externos) ela nem é carregada.
public nonisolated struct Endereco: Sendable {
    public let inicio: URL
    public let hospedes: Set<String>

    public init(inicio: URL, hospedes: Set<String>) {
        self.inicio = inicio
        self.hospedes = hospedes
    }

    public static let muse = Endereco(inicio: URL(string: "https://muse.ai/")!, hospedes: ["muse.ai", "www.muse.ai", "agent.meta.ai"])

    func permitePonte(_ url: URL?) -> Bool {
        guard let url, let host = url.host()?.lowercased(), hospedes.contains(host) else { return false }
        return url.scheme == inicio.scheme
    }
}

/// Lista de contas em disco. Sem segredos dentro.
public nonisolated struct LivroDeContas: Sendable {
    let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public static let padrao = LivroDeContas(
        arquivo: URL.applicationSupportDirectory.appending(path: "Central Muse/contas.json"))

    public func ler() throws -> [Conta] {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return [] }
        return try JSONDecoder().decode([Conta].self, from: Data(contentsOf: arquivo))
    }

    public func gravar(_ contas: [Conta]) throws {
        try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(contas).write(to: arquivo, options: .atomic)
    }
}
