// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "RMX750", platforms: [.macOS(.v14)],
  targets: [
    .target(
      name: "DSP",
      linkerSettings: [.linkedFramework("AudioToolbox"), .linkedFramework("CoreAudio")]),
    .target(name: "Station", dependencies: ["DSP"]),
    .executableTarget(name: "RMX750", dependencies: ["Station", "DSP"]),
    .testTarget(name: "StationTests", dependencies: ["Station", "DSP"]),
  ], cxxLanguageStandard: .cxx17
)
