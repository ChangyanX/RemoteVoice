// swift-tools-version: 6.0
// RemoteVoice — Siri Remote (A2854) as a programmable Mac remote with push-to-talk through the remote's microphone.
// License: GPL-3.0-only (includes code derived from SayAll, HD838A/remote-mic-app).
import PackageDescription

let package = Package(
    name: "RemoteVoice",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "RemoteVoice",
            path: "Sources/RemoteVoice",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOKit"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("Security"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "RemoteVoiceTests",
            dependencies: ["RemoteVoice"],
            path: "Tests/RemoteVoiceTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
