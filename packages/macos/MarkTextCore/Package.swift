// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "MarkTextCore",
  platforms: [.macOS("27.0")],
  products: [.library(name: "MarkTextCore", targets: ["MarkTextCore"])],
  targets: [
    .target(
      name: "CED",
      exclude: ["LICENSE"],
      cxxSettings: [.headerSearchPath("."), .unsafeFlags(["-w", "-Wno-c++11-narrowing"])]
    ),
    .target(name: "MarkTextCore", dependencies: ["CED"], resources: [.copy("CodePages")]),
    .testTarget(name: "MarkTextCoreTests", dependencies: ["MarkTextCore"], resources: [.copy("Fixtures")]),
  ],
  cxxLanguageStandard: .cxx17
)
