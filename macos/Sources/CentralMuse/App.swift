import AppKit
import Nucleo
import SwiftUI

/// Dono da central e da promessa de que o app aberto tem janela. Nada aqui depende de a janela já ter aparecido.
final class Delegado: NSObject, NSApplicationDelegate {
    static let principal = "principal"
    let central = Central()
    let atualizador = Atualizador()
    var abrirPrincipal: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Fica fora da tela para continuar com a janela fechada.
        Task { await central.acompanhar() }
        Task { await atualizador.acompanhar() }
        // Rede de segurança: se o sistema não apresentou a janela, o app apresenta.
        Task {
            try? await Task.sleep(for: .seconds(1))
            if !temPrincipal { mostrarPrincipal() }
        }
    }

    // `hasVisibleWindows` não serve: os bastidores contam como janelas visíveis.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        mostrarPrincipal()
        return false
    }

    private var janelaPrincipal: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(Self.principal) == true }
    }

    private var temPrincipal: Bool { janelaPrincipal.map { $0.isVisible || $0.isMiniaturized } ?? false }

    private func mostrarPrincipal() {
        if let janela = janelaPrincipal, janela.isMiniaturized { janela.deminiaturize(nil) } else { abrirPrincipal?() }
        NSApp.activate()
    }

    // Fechar a janela não para os avisos de aprovação. Sair é ⌘Q.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct CentralMuseApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) private var delegado
    @Environment(\.openWindow) private var abrirJanela

    private var central: Central { delegado.central }

    var body: some Scene {
        // Aqui, e não na tela: o clique no Dock precisa funcionar mesmo que a janela nunca tenha aparecido.
        let _ = delegado.abrirPrincipal = { abrirJanela(id: Delegado.principal) }
        Window("Central Muse", id: Delegado.principal) {
            RaizView(central: central, atualizador: delegado.atualizador).frame(minWidth: 820, minHeight: 560)
        }
        .defaultSize(width: 1320, height: 860)
        // Sem isto o app pode abrir sem janela nenhuma. `.restorationBehavior(.disabled)` também resolve, mas esquece o tamanho.
        .defaultLaunchBehavior(.presented)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Buscar atualização…") {
                    delegado.abrirPrincipal?()
                    Task { await delegado.atualizador.procurar(pedido: true) }
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("Adicionar agente") { central.adicionarAgente() }.keyboardShortcut("n")
            }
            CommandMenu("Agentes") {
                Button("Todos os agentes") { central.lugar = .mural }.keyboardShortcut("0")
                Button("Aprovações") { central.lugar = .aprovacoes }.keyboardShortcut("a", modifiers: [.command, .shift])
                Button("Mensagem para todos") { central.lugar = .mural; central.focoNaMensagem += 1 }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("Recarregar") { recarregar() }.keyboardShortcut("r")
                Divider()
                ForEach(Array(central.contas.enumerated()), id: \.element.id) { i, conta in
                    if i < 9 {
                        Button(conta.nome) { central.lugar = .agente(conta.id) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                    } else {
                        Button(conta.nome) { central.lugar = .agente(conta.id) }
                    }
                }
            }
        }
        Settings { AjustesView() }
    }

    private func recarregar() {
        if case .agente(let id) = central.lugar { central.sessoes[id]?.recarregar() } else { central.sessoes.values.forEach { $0.recarregar() } }
    }
}
