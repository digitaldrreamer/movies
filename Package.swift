// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Nocturne",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Nocturne", targets: ["Nocturne"]),
        .executable(name: "nocturne-cli", targets: ["NocturneCLI"])
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .target(name: "NocturneCore", dependencies: ["CSQLite"]),
        .target(name: "CMediaBridge", publicHeadersPath: "include", linkerSettings: [.linkedLibrary("dl")]),
        .executableTarget(name: "Nocturne", dependencies: ["NocturneCore", "CMediaBridge"], resources: [.copy("Resources")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .executableTarget(name: "NocturneCLI", dependencies: ["NocturneCore"]),
        .executableTarget(name: "nocturne-checks", dependencies: ["NocturneCore"], path: "Tests/NocturneCoreTests")
    ],
    swiftLanguageModes: [.v5]
)
