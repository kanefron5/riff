// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Riff",
    defaultLocalization: "ru",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "RiffDiagnostics", path: "Sources/Diagnostics"),
        .target(name: "RiffLocalization", path: "Sources/Localization", resources: [.process("Resources")]),
        // App
        .executableTarget(name: "Riff", dependencies: [
            "AlbumFeature",
            "AlbumsFeature",
            "AppState",
            "ArtistFeature",
            "ArtistsFeature",
            "DialogsFeature",
            "FavoritesFeature",
            "ProfileFeature",
            "HomeFeature",
            "InspectorFeature",
            "LyricsFeature",
            "NavigationFeature",
            "PlayerFeature",
            "PlaylistFeature",
            "PlaylistsFeature",
            "ReplaysFeature",
            "RiffData",
            "RiffUI",
            "SearchFeature",
            "SettingsFeature",
            "SidebarFeature",
            "TracksFeature"
        ], path: "Sources/App"),

        // Audio
        .target(name: "RiffPlayback", dependencies: ["AudioSupport", "RiffDomain"], path: "Sources/Audio/Playback"),
        .target(name: "AudioSupport", path: "Sources/Audio/Support"),

        // Data
        .target(name: "RiffData", dependencies: ["AudioSupport", "RiffDomain", "RiffNetwork"], path: "Sources/Data/Library", resources: [.copy("AudioModel")]),
        .target(name: "RiffNetwork", dependencies: ["RiffDomain"], path: "Sources/Data/Network"),

        // Domain
        .target(name: "RiffDomain", path: "Sources/Domain"),

        // Feature / Catalog
        .target(name: "AlbumsFeature", dependencies: ["CatalogFeature", "RiffDomain"], path: "Sources/Feature/Catalog/Albums"),
        .target(name: "ArtistsFeature", dependencies: ["CatalogFeature", "RiffDomain"], path: "Sources/Feature/Catalog/Artists"),
        .target(name: "PlaylistsFeature", dependencies: ["AppState", "CatalogFeature", "RiffDomain", "RiffUI"], path: "Sources/Feature/Catalog/Playlists"),
        .target(name: "CatalogFeature", dependencies: ["AppState", "MusicUI", "RiffDomain", "RiffUI", "WelcomeFeature"], path: "Sources/Feature/Catalog/Shared"),

        // Feature / Collection
        .target(name: "AlbumFeature", dependencies: ["CollectionFeature", "RiffDomain", "RiffUI"], path: "Sources/Feature/Collection/Album"),
        .target(name: "ArtistFeature", dependencies: ["AppState", "CollectionFeature", "MusicUI", "RiffDomain", "RiffUI"], path: "Sources/Feature/Collection/Artist"),
        .target(name: "FavoritesFeature", dependencies: ["CollectionFeature", "RiffDomain", "RiffUI"], path: "Sources/Feature/Collection/Favorites"),
        .target(name: "PlaylistFeature", dependencies: ["CollectionFeature", "RiffDomain", "RiffUI"], path: "Sources/Feature/Collection/Playlist"),
        .target(name: "ReplaysFeature", dependencies: ["CollectionFeature", "RiffDomain", "RiffUI"], path: "Sources/Feature/Collection/Replays"),
        .target(name: "CollectionFeature", dependencies: ["AppState", "MusicUI", "RiffDomain", "RiffPlayback", "RiffUI", "WelcomeFeature"], path: "Sources/Feature/Collection/Shared"),
        .target(name: "TracksFeature", dependencies: ["CollectionFeature", "RiffDomain", "RiffUI"], path: "Sources/Feature/Collection/Tracks"),

        // Feature
        .target(name: "HistoryFeature", dependencies: ["AppState", "MusicUI", "RiffDomain", "RiffUI"], path: "Sources/Feature/History"),
        .target(name: "ProfileFeature", dependencies: ["HistoryFeature", "AppState", "MusicUI", "RiffDomain", "RiffUI"], path: "Sources/Feature/Profile"),
        .target(name: "HomeFeature", dependencies: ["AppState", "MusicUI", "RiffDomain", "RiffNetwork", "RiffUI", "WelcomeFeature"], path: "Sources/Feature/Home"),
        .target(name: "SearchFeature", dependencies: ["AppState", "CollectionFeature", "MusicUI", "RiffDomain", "RiffUI"], path: "Sources/Feature/Search"),
        .target(name: "WelcomeFeature", dependencies: ["AppState", "RiffUI"], path: "Sources/Feature/Welcome"),

        // Feature / Navigation
        .target(name: "DialogsFeature", dependencies: ["AppState", "RiffUI"], path: "Sources/Feature/Navigation/Dialogs"),
        .target(name: "SidebarFeature", dependencies: ["AppState", "MusicUI", "RiffDomain", "RiffUI"], path: "Sources/Feature/Navigation/Sidebar"),
        .target(name: "NavigationFeature", dependencies: ["AppState", "RiffUI"], path: "Sources/Feature/Navigation/TopBar"),

        // Feature / Player
        .target(name: "PlayerFeature", dependencies: ["AppState", "MusicUI", "RiffDomain", "RiffPlayback", "RiffUI"], path: "Sources/Feature/Player/Bar"),
        .target(name: "InspectorFeature", dependencies: [
            "AppState",
            "NowPlayingFeature",
            "QueueFeature",
            "RiffDomain",
            "RiffPlayback",
            "RiffUI"
        ], path: "Sources/Feature/Player/Inspector"),
        .target(name: "LyricsFeature", dependencies: ["AppState", "RiffDomain", "RiffPlayback", "RiffUI"], path: "Sources/Feature/Player/Lyrics"),
        .target(name: "NowPlayingFeature", dependencies: ["AppState", "MusicUI", "RiffDomain", "RiffUI"], path: "Sources/Feature/Player/NowPlaying"),
        .target(name: "QueueFeature", dependencies: ["MusicUI", "RiffDomain", "RiffPlayback", "RiffUI"], path: "Sources/Feature/Player/Queue"),

        // Feature / Settings
        .target(name: "CrossfadeSettingsFeature", dependencies: ["AppState", "RiffPlayback", "RiffUI", "SettingsUI"], path: "Sources/Feature/Settings/Crossfade"),
        .target(name: "DeveloperSettingsFeature", dependencies: ["AppState", "MusicUI", "RiffUI", "SettingsUI"], path: "Sources/Feature/Settings/Developer"),
        .target(name: "LibrarySettingsFeature", dependencies: ["AppState", "RiffDomain", "RiffUI", "SettingsUI"], path: "Sources/Feature/Settings/Library"),
        .target(name: "RecommendationSettingsFeature", dependencies: ["AppState", "RiffDomain", "RiffUI", "SettingsUI"], path: "Sources/Feature/Settings/Recommendation"),
        .target(name: "SettingsFeature", dependencies: [
            "AppState",
            "AudioSupport",
            "CrossfadeSettingsFeature",
            "DeveloperSettingsFeature",
            "LibrarySettingsFeature",
            "RecommendationSettingsFeature",
            "RiffDomain",
            "RiffUI",
            "StorageSettingsFeature"
        ], path: "Sources/Feature/Settings/Root", resources: [.copy("Assets")]),
        .target(name: "SettingsUI", dependencies: ["RiffUI"], path: "Sources/Feature/Settings/Shared"),
        .target(name: "StorageSettingsFeature", dependencies: ["AppState", "RiffDomain", "RiffUI", "SettingsUI"], path: "Sources/Feature/Settings/Storage"),

        // Presentation
        .target(name: "AppState", dependencies: ["RiffDomain", "RiffPlayback"], path: "Sources/Presentation/AppState"),
        .target(name: "MusicUI", dependencies: ["AppState", "RiffDomain", "RiffUI"], path: "Sources/Presentation/MusicUI"),
        .target(name: "RiffUI", dependencies: ["RiffDomain"], path: "Sources/Presentation/RiffUI"),

        // Tests
        .testTarget(name: "RiffTests", dependencies: [
            "AppState", "AudioSupport", "CollectionFeature", "HistoryFeature", "ProfileFeature",
            "HomeFeature", "MusicUI", "RiffData", "RiffDomain", "RiffNetwork",
            "RiffPlayback", "RiffUI", "SearchFeature", "SettingsFeature", "SidebarFeature"
        ])
    ],
    swiftLanguageModes: [.v5]
)

for target in package.targets where target.name != "RiffLocalization" {
    target.dependencies.append("RiffLocalization")
}

for target in package.targets where target.name != "RiffDiagnostics" && target.name != "RiffLocalization" {
    target.dependencies.append("RiffDiagnostics")
}

for target in package.targets {
    target.swiftSettings = (target.swiftSettings ?? []) + [.unsafeFlags(["-warnings-as-errors"])]
}
