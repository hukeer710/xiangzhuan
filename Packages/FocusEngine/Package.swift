// swift-tools-version: 6.0
import PackageDescription

// 不依赖 SwiftUI / RealityKit / UIKit 的纯 Swift 逻辑，可以在 Mac 上直接 `swift test`，不用开模拟器。
// - FocusEngine：专注计时的状态机
// - IncenseGeometry：香篆路径的几何计算（燃烧进度对应路径上的哪个点、哪一段已经烧过）
let package = Package(
    name: "FocusEngine",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "FocusEngine", targets: ["FocusEngine"]),
        .library(name: "IncenseGeometry", targets: ["IncenseGeometry"]),
    ],
    targets: [
        .target(name: "FocusEngine"),
        .testTarget(name: "FocusEngineTests", dependencies: ["FocusEngine", "IncenseGeometry"]),
        // 灰和粉每次触摸都要算几千个格子，调试版也开优化，不然会卡手。
        .target(name: "IncenseGeometry", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .testTarget(name: "IncenseGeometryTests", dependencies: ["IncenseGeometry"]),
    ]
)
