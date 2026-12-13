// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "MIDIFoundry",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "MIDIFoundry", targets: ["MIDIFoundry"])],
    targets: [
        .target(name: "MusicCore"),
        .target(name: "AppCore", linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("UniformTypeIdentifiers")]),
        .target(name: "MIDICore"),
        .target(name: "AudioCore", linkerSettings: [.linkedFramework("AVFoundation"), .linkedFramework("AudioToolbox")]),
        .target(name: "MusicUI", dependencies: ["MusicCore"]),
        .target(name: "Melograph", dependencies: ["MusicCore", "MIDICore", "AudioCore", "MusicUI", "AppCore"],
            resources: [.copy("Web"), .copy("Sample")], linkerSettings: [.linkedFramework("AVFoundation"), .linkedFramework("AVKit"), .linkedFramework("AppKit"), .linkedFramework("AudioToolbox"), .linkedFramework("WebKit")]),
        .target(name: "Glyphone", dependencies: ["MusicCore", "MIDICore", "AudioCore", "MusicUI", "AppCore"],
            linkerSettings: [.linkedFramework("AVFoundation"), .linkedFramework("AppKit"), .linkedFramework("AudioToolbox"), .linkedFramework("CoreAudio")]),
        .executableTarget(name: "MIDIFoundry", dependencies: ["Melograph", "Glyphone", "AppCore"]),
        .testTarget(name: "CoreTests", dependencies: ["MusicCore", "MIDICore", "MusicUI", "AudioCore", "AppCore"]),
    ]
)
