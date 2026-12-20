// swift-tools-version: 6.0
import PackageDescription

// XcodeGen is not installed and Xcode is not selected on this Mac, so the prototype builds with SwiftPM.
// Swift 5 language mode: AppKit callbacks (Carbon hotkey, NSEvent monitors) are not yet worth strict concurrency.
let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

// Which look macOS draws depends on the SDK a binary says it was built with, not on the macOS it runs on. SwiftPM's default build
// system stamps the SDK as equal to the deployment target (14.0), so on macOS 26 and later the app got the old, pre-Liquid-Glass
// look. This keeps the minimum at macOS 14 (it still runs there, with the older look) and stamps the SDK the app is really built
// with. `scripts/bundle.sh` prints the stamp and warns if it falls behind `xcrun --show-sdk-version`. The value only has to be 26.0
// or later for the new look. Keep it at the installed SDK so newer system behaviour is not held back.
// ASSUMED: SwiftPM allows `unsafeFlags` in a root package. It is not allowed in a dependency, and nothing depends on this package.
let sdkStamp: [LinkerSetting] = [
    .unsafeFlags([
        "-Xlinker", "-platform_version", "-Xlinker", "macos", "-Xlinker", "14.0", "-Xlinker", "27.2",
        "-Lbindings/swift/lib", "-lannote_core",
    ])
]

let package = Package(
    name: "Annote",
    platforms: [.macOS(.v14)],
    targets: [
        // C ABI bridge to the shared Rust core (libannote_core.a).
        .target(name: "CAnnoteCore", path: "Sources/CAnnoteCore"),
        // Pure logic + Swift wrappers over CAnnoteCore. No AppKit. Everything here is covered by AnnoteChecks.
        .target(name: "AnnoteCore", dependencies: ["CAnnoteCore"], swiftSettings: v5),
        // The app. Split from AnnoteCore so the state machine (AppModel) is checked against fake services.
        .target(name: "AnnoteApp", dependencies: ["AnnoteCore"], path: "Sources/AnnoteApp", swiftSettings: v5),
        .executableTarget(name: "Annote", dependencies: ["AnnoteApp"], path: "Sources/Annote", swiftSettings: v5, linkerSettings: sdkStamp),
        // A plain executable instead of a test target: Swift Testing and XCTest need the Xcode license (needs sudo) here.
        .executableTarget(name: "AnnoteChecks", dependencies: ["AnnoteCore", "AnnoteApp"], swiftSettings: v5, linkerSettings: sdkStamp),
    ]
)
