// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "SwiftOffice",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "EngineHost", resources: [.copy("Resources/host.js"), .copy("Resources/edit.js"), .copy("Resources/commands.js"), .copy("Resources/show.js"), .copy("Resources/office.js"), .copy("Resources/more.js"), .copy("Resources/motion.js"), .copy("Resources/media.js"), .copy("Resources/vba.js"), .copy("Resources/vbaobjects.js"), .copy("Resources/art.js"), .copy("Resources/agent.js")],
                swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "PageRender", dependencies: ["EngineHost"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "AgentTools", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "swiftoffice-mcp", dependencies: ["AgentTools"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "SwiftOffice", dependencies: ["EngineHost", "PageRender", "AgentTools"], exclude: ["Resources"],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "qo-probe", dependencies: ["EngineHost", "PageRender"],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
