// swift-tools-version: 6.2
import PackageDescription

let ajustes: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

let package = Package(
    name: "CentralMuse",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "Nucleo", swiftSettings: ajustes),
        .executableTarget(name: "CentralMuse", dependencies: ["Nucleo"], swiftSettings: ajustes),
        // Provas sem janela, contra a página de ensaio local. Não vai no app.
        .executableTarget(name: "Provas", dependencies: ["Nucleo"], swiftSettings: ajustes),
    ]
)
