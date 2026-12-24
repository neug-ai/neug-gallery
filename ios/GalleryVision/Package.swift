// swift-tools-version: 5.9
import Foundation
import PackageDescription

// Allow a pre-fetched, checksum-verified framework for offline builds.
let local = "opencv2.xcframework"
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let opencv: Target = FileManager.default.fileExists(atPath: root.appendingPathComponent(local).path)
  ? .binaryTarget(name: "opencv2", path: local)
  : .binaryTarget(name: "opencv2",
      url: "https://github.com/yeatse/opencv-spm/releases/download/4.13.0/opencv2.xcframework.zip",
      checksum: "41fc3bf0f2af1660e24694a3e05d5c56e5869a133cea7084a7e262d54dd5b675")

let package = Package(
  name: "GalleryVision", platforms: [.iOS(.v15)],
  products: [.library(name: "GalleryVision", targets: ["GalleryVision"])],
  targets: [
    opencv,
    .target(name: "GalleryVision", dependencies: ["opencv2"], publicHeadersPath: "include",
      linkerSettings: [.linkedFramework("AVFoundation"), .linkedFramework("CoreImage"),
        .linkedFramework("CoreMedia"), .linkedFramework("CoreVideo"), .linkedFramework("Accelerate"),
        .linkedLibrary("c++")])
  ], cxxLanguageStandard: .cxx17)
