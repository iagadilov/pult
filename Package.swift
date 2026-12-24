// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "session-pult",
    platforms: [.macOS(.v14)],
    targets: [
        // Сбор данных и правила. Без интерфейса, покрыт тестами.
        .target(name: "PultCore"),
        // Приложение-островок и команды --dump / --snapshot.
        .executableTarget(name: "pult", dependencies: ["PultCore"]),
        .testTarget(name: "PultCoreTests", dependencies: ["PultCore"]),
    ]
)
