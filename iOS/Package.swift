// swift-tools-version:5.9
// Tests of the pure list logic (no simulator needed): `swift test` in this folder.
// The app itself is built from GoodsList.xcodeproj.
import PackageDescription

let package = Package(
    name: "GoodsListLogic",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "GoodsListLogic",
            path: "GoodsList",
            exclude: [
                "AppModel.swift", "Assets.xcassets", "EmojiPicker.swift", "Info.plist",
                "KeychainStore.swift", "ListQueue.swift", "ListView.swift", "OfflineStore.swift",
                "PhotoProcessor.swift", "PhotoViews.swift", "Prompts.swift", "RootView.swift", "SettingsView.swift",
                "GoodsListApp.swift", "Suggestions.swift", "Theme.swift", "AboutView.swift", "Fonts", "de.lproj", "en.lproj", "words.json", "PrivacyInfo.xcprivacy",
            ],
            sources: ["Models.swift", "PendingOps.swift", "LocalLists.swift", "OfflineState.swift", "EmojiText.swift", "Amount.swift", "Links.swift", "APIClient.swift", "CertTrust.swift", "ServerFinder.swift"]
        ),
        .testTarget(name: "GoodsListLogicTests", dependencies: ["GoodsListLogic"], path: "Tests"),
    ]
)
