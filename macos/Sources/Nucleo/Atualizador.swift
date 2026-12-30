import AppKit
import CryptoKit
import Observation
import SwiftUI

/// Procura versão nova nas releases do repositório privado e troca o app.
/// O acesso é o do GitHub CLI já logado neste Mac: o app não traz nem guarda token.
@Observable
public final class Atualizador {
    public nonisolated struct Nova: Equatable, Sendable {
        public let versao, tag, resumo: String
    }

    static let repositorio = "Mordisquinha/central-muse"
    nonisolated static let pacote = "Central-Muse-Mac.zip"

    public private(set) var nova: Nova?
    public private(set) var ocupado = false
    /// Motivo de não conseguir procurar; aparece na barra lateral.
    public private(set) var semAcesso: String?
    public var perguntando = false
    public var aviso: String?

    public init() {}

    public var atual: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    public func acompanhar() async {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        try? await Task.sleep(for: .seconds(3))
        while !Task.isCancelled {
            await procurar()
            try? await Task.sleep(for: .seconds(6 * 3600))
        }
    }

    /// Com `pedido`, a pessoa clicou e sempre recebe resposta.
    public func procurar(pedido: Bool = false) async {
        guard !ocupado else { return }
        do {
            let resposta = try await Self.gh(["api", "repos/\(Self.repositorio)/releases/latest"])
            semAcesso = nil
            let achada = Self.ler(resposta, atual: atual)
            // Pergunta uma vez por versão; o aviso na barra lateral fica.
            if let achada, achada != nova || pedido { perguntando = true }
            nova = achada
            if achada == nil, pedido { aviso = "Você já tem a versão mais recente (\(atual))." }
        } catch {
            semAcesso = error.localizedDescription
            if pedido { aviso = "Não consegui procurar. \(error.localizedDescription)" }
        }
    }

    public nonisolated static func ler(_ dados: Data, atual: String) -> Nova? {
        struct Release: Decodable {
            struct Arquivo: Decodable { let name: String, digest: String? }
            let tag_name: String, draft: Bool, prerelease: Bool, assets: [Arquivo]
        }
        guard let r = try? JSONDecoder().decode(Release.self, from: dados), !r.draft, !r.prerelease,
              r.tag_name.wholeMatch(of: /v\d+(\.\d+){1,3}/) != nil,
              let resumo = r.assets.first(where: { $0.name == pacote })?.digest, resumo.wholeMatch(of: /sha256:[0-9a-f]{64}/) != nil
        else { return nil }
        let versao = String(r.tag_name.dropFirst())
        guard versao.compare(atual, options: .numeric) == .orderedDescending else { return nil }
        return Nova(versao: versao, tag: r.tag_name, resumo: String(resumo.dropFirst(7)))
    }

    public func atualizar() async {
        guard let nova, !ocupado else { return }
        ocupado = true
        defer { ocupado = false }
        do {
            let app = Bundle.main.bundleURL, f = FileManager.default
            guard f.isWritableFile(atPath: app.deletingLastPathComponent().path) else { throw Falha("Não posso escrever na pasta do app.") }
            let pasta = try f.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
            _ = try await Self.gh(["release", "download", nova.tag, "-R", Self.repositorio, "-p", Self.pacote, "-D", pasta.path])
            let zip = pasta.appending(path: Self.pacote)
            let resumo = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
            guard resumo == nova.resumo else { throw Falha("O arquivo chegou diferente do publicado.") }
            let aberto = pasta.appending(path: "aberto")
            _ = try await Self.rodar("/usr/bin/ditto", ["-x", "-k", zip.path, aberto.path])
            let novo = aberto.appending(path: "Central Muse.app")
            _ = try await Self.rodar("/usr/bin/codesign", ["--verify", "--strict", novo.path])
            let info = NSDictionary(contentsOf: novo.appending(path: "Contents/Info.plist"))
            guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  info?["CFBundleShortVersionString"] as? String == nova.versao else { throw Falha("O pacote não é a versão anunciada do Central Muse.") }

            // Por renomeação: ou o novo fica no lugar, ou o antigo volta.
            let antigo = pasta.appending(path: "anterior.app")
            try f.moveItem(at: app, to: antigo)
            do { try f.moveItem(at: novo, to: app) } catch {
                try? f.moveItem(at: antigo, to: app)
                throw error
            }
            try reabrir(app, limpar: pasta)
            NSApp.terminate(nil)
        } catch {
            aviso = "Não atualizei. \(error.localizedDescription)"
        }
    }

    /// Um processo à parte espera este sair e abre o app novo.
    private func reabrir(_ app: URL, limpar: URL) throws {
        let p = Process()
        p.executableURL = URL(filePath: "/bin/sh")
        p.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; if [ -n "$4" ]; then /usr/bin/open -n --env CFFIXED_USER_HOME="$4" "$2"; else /usr/bin/open -n "$2"; fi; rm -rf "$3""#,
                       "sh", String(ProcessInfo.processInfo.processIdentifier), app.path, limpar.path,
                       ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? ""]
        try p.run()
    }

    nonisolated struct Falha: LocalizedError {
        let errorDescription: String?
        init(_ texto: String) { errorDescription = texto }
    }

    @concurrent private nonisolated static func gh(_ argumentos: [String]) async throws -> Data {
        let lugares = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", NSHomeDirectory() + "/.local/bin/gh"]
        guard let caminho = lugares.first(where: FileManager.default.isExecutableFile) else {
            throw Falha("Instale o GitHub CLI (cli.github.com) e rode: gh auth login")
        }
        do { return try await rodar(caminho, argumentos) } catch {
            throw Falha("O GitHub CLI não conseguiu ler o repositório. Confira a internet e rode: gh auth login")
        }
    }

    @concurrent private nonisolated static func rodar(_ programa: String, _ argumentos: [String]) async throws -> Data {
        let p = Process(), saida = Pipe()
        p.executableURL = URL(filePath: programa)
        p.arguments = argumentos
        p.standardOutput = saida
        p.standardError = FileHandle.nullDevice
        p.environment = ProcessInfo.processInfo.environment.merging(["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1"]) { _, novo in novo }
        try p.run()
        let limite = DispatchWorkItem { p.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 120, execute: limite)
        let dados = saida.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        limite.cancel()
        guard p.terminationStatus == 0 else { throw Falha("\(URL(filePath: programa).lastPathComponent) falhou.") }
        return dados
    }
}

/// Aviso no pé da barra lateral, e a pergunta quando a versão aparece.
struct AvisoDeVersao: View {
    @Bindable var atualizador: Atualizador

    var body: some View {
        Group {
            if let nova = atualizador.nova {
                Button { Task { await atualizador.atualizar() } } label: {
                    HStack(spacing: 8) {
                        if atualizador.ocupado { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.down.circle.fill") }
                        Text(atualizador.ocupado ? "Atualizando…" : "Atualizar para \(nova.versao)")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).controlSize(.large).disabled(atualizador.ocupado)
            } else if let motivo = atualizador.semAcesso {
                Text("Não consigo procurar versão nova").font(.caption).foregroundStyle(.secondary).help(motivo)
            }
        }
        .alert("Versão \(atualizador.nova?.versao ?? "") disponível", isPresented: $atualizador.perguntando) {
            Button("Atualizar e reabrir") { Task { await atualizador.atualizar() } }
            Button("Depois", role: .cancel) {}
        } message: {
            Text("Você usa a \(atualizador.atual). Os logins continuam. Texto ainda não enviado numa página se perde.")
        }
        .alert("Central Muse", isPresented: .init(get: { atualizador.aviso != nil }, set: { if !$0 { atualizador.aviso = nil } })) {
            Button("OK") {}
        } message: {
            Text(atualizador.aviso ?? "")
        }
    }
}
