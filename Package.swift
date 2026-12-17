// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "Stash", platforms: [.macOS(.v14)], targets: [
    .target(name: "Vault", linkerSettings: [.linkedLibrary("sqlite3")]),
    .executableTarget(name: "Stash", dependencies: ["Vault"]),
    .executableTarget(name: "StashWorker", dependencies: ["Vault"]),
    .testTarget(name: "VaultTests", dependencies: ["Vault"])
])
