// swift-tools-version:5.9
import PackageDescription

// The icon is linked into the binary itself because the same binary is copied into every .app bundle,
// where a SwiftPM resource bundle would not be found.
let icon = Context.packageDirectory + "/Resources/icon.jpg"
let prompt = Context.packageDirectory + "/AGENT_SETUP.md"

let package = Package(
    name: "iconotify",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "iconotify",
            path: "Sources/iconotify",
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__iconotify_icon", "-Xlinker", icon,
                                "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__agent_prompt", "-Xlinker", prompt])
            ]
        )
    ]
)
