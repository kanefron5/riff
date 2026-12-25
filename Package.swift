// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Riffvelio",
    defaultLocalization: "ru",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "RiffvelioDiagnostics", path: "Sources/Diagnostics"),
        .target(name: "RiffvelioLocalization", path: "Sources/Localization", resources: [.process("Resources")]),
        // App
        .executableTarget(name: "Riffvelio", dependencies: [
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
            "RiffvelioData",
            "RiffvelioUI",
            "SearchFeature",
            "SettingsFeature",
            "SidebarFeature",
            "TracksFeature"
        ], path: "Sources/App"),

        // Audio
        .target(name: "RiffvelioPlayback", dependencies: ["AudioSupport", "RiffvelioDomain"], path: "Sources/Audio/Playback"),
        .target(name: "AudioSupport", path: "Sources/Audio/Support"),

        // Data
        .target(name: "RiffvelioData", dependencies: ["AudioSupport", "RiffvelioDomain", "RiffvelioNetwork"], path: "Sources/Data/Library", resources: [.copy("AudioModel")]),
        .target(name: "RiffvelioNetwork", dependencies: ["RiffvelioDomain"], path: "Sources/Data/Network"),

        // Domain
        .target(name: "RiffvelioDomain", path: "Sources/Domain"),

        // Feature / Catalog
        .target(name: "AlbumsFeature", dependencies: ["CatalogFeature", "RiffvelioDomain"], path: "Sources/Feature/Catalog/Albums"),
        .target(name: "ArtistsFeature", dependencies: ["CatalogFeature", "RiffvelioDomain"], path: "Sources/Feature/Catalog/Artists"),
        .target(name: "PlaylistsFeature", dependencies: ["AppState", "CatalogFeature", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Catalog/Playlists"),
        .target(name: "CatalogFeature", dependencies: ["AppState", "MusicUI", "RiffvelioDomain", "RiffvelioUI", "WelcomeFeature"], path: "Sources/Feature/Catalog/Shared"),

        // Feature / Collection
        .target(name: "AlbumFeature", dependencies: ["CollectionFeature", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Collection/Album"),
        .target(name: "ArtistFeature", dependencies: ["AppState", "CollectionFeature", "MusicUI", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Collection/Artist"),
        .target(name: "FavoritesFeature", dependencies: ["CollectionFeature", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Collection/Favorites"),
        .target(name: "PlaylistFeature", dependencies: ["CollectionFeature", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Collection/Playlist"),
        .target(name: "ReplaysFeature", dependencies: ["CollectionFeature", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Collection/Replays"),
        .target(name: "CollectionFeature", dependencies: ["AppState", "MusicUI", "RiffvelioDomain", "RiffvelioPlayback", "RiffvelioUI", "WelcomeFeature"], path: "Sources/Feature/Collection/Shared"),
        .target(name: "TracksFeature", dependencies: ["CollectionFeature", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Collection/Tracks"),

        // Feature
        .target(name: "HistoryFeature", dependencies: ["AppState", "MusicUI", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/History"),
        .target(name: "ProfileFeature", dependencies: ["HistoryFeature", "AppState", "MusicUI", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Profile"),
        .target(name: "HomeFeature", dependencies: ["AppState", "MusicUI", "RiffvelioDomain", "RiffvelioNetwork", "RiffvelioUI", "WelcomeFeature"], path: "Sources/Feature/Home"),
        .target(name: "SearchFeature", dependencies: ["AppState", "CollectionFeature", "MusicUI", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Search"),
        .target(name: "WelcomeFeature", dependencies: ["AppState", "RiffvelioUI"], path: "Sources/Feature/Welcome"),

        // Feature / Navigation
        .target(name: "DialogsFeature", dependencies: ["AppState", "RiffvelioUI"], path: "Sources/Feature/Navigation/Dialogs"),
        .target(name: "SidebarFeature", dependencies: ["AppState", "MusicUI", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Navigation/Sidebar"),
        .target(name: "NavigationFeature", dependencies: ["AppState", "RiffvelioUI"], path: "Sources/Feature/Navigation/TopBar"),

        // Feature / Player
        .target(name: "PlayerFeature", dependencies: ["AppState", "MusicUI", "RiffvelioDomain", "RiffvelioPlayback", "RiffvelioUI"], path: "Sources/Feature/Player/Bar"),
        .target(name: "InspectorFeature", dependencies: [
            "AppState",
            "NowPlayingFeature",
            "QueueFeature",
            "RiffvelioDomain",
            "RiffvelioPlayback",
            "RiffvelioUI"
        ], path: "Sources/Feature/Player/Inspector"),
        .target(name: "LyricsFeature", dependencies: ["AppState", "RiffvelioDomain", "RiffvelioPlayback", "RiffvelioUI"], path: "Sources/Feature/Player/Lyrics"),
        .target(name: "NowPlayingFeature", dependencies: ["AppState", "MusicUI", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Feature/Player/NowPlaying"),
        .target(name: "QueueFeature", dependencies: ["MusicUI", "RiffvelioDomain", "RiffvelioPlayback", "RiffvelioUI"], path: "Sources/Feature/Player/Queue"),

        // Feature / Settings
        .target(name: "CrossfadeSettingsFeature", dependencies: ["AppState", "RiffvelioPlayback", "RiffvelioUI", "SettingsUI"], path: "Sources/Feature/Settings/Crossfade"),
        .target(name: "DeveloperSettingsFeature", dependencies: ["AppState", "MusicUI", "RiffvelioUI", "SettingsUI"], path: "Sources/Feature/Settings/Developer"),
        .target(name: "LibrarySettingsFeature", dependencies: ["AppState", "RiffvelioDomain", "RiffvelioUI", "SettingsUI"], path: "Sources/Feature/Settings/Library"),
        .target(name: "RecommendationSettingsFeature", dependencies: ["AppState", "RiffvelioDomain", "RiffvelioUI", "SettingsUI"], path: "Sources/Feature/Settings/Recommendation"),
        .target(name: "SettingsFeature", dependencies: [
            "AppState",
            "AudioSupport",
            "CrossfadeSettingsFeature",
            "DeveloperSettingsFeature",
            "LibrarySettingsFeature",
            "RecommendationSettingsFeature",
            "RiffvelioDomain",
            "RiffvelioUI",
            "StorageSettingsFeature"
        ], path: "Sources/Feature/Settings/Root", resources: [.copy("Assets")]),
        .target(name: "SettingsUI", dependencies: ["RiffvelioUI"], path: "Sources/Feature/Settings/Shared"),
        .target(name: "StorageSettingsFeature", dependencies: ["AppState", "RiffvelioDomain", "RiffvelioUI", "SettingsUI"], path: "Sources/Feature/Settings/Storage"),

        // Presentation
        .target(name: "AppState", dependencies: ["RiffvelioDomain", "RiffvelioPlayback"], path: "Sources/Presentation/AppState"),
        .target(name: "MusicUI", dependencies: ["AppState", "RiffvelioDomain", "RiffvelioUI"], path: "Sources/Presentation/MusicUI"),
        .target(name: "RiffvelioUI", dependencies: ["RiffvelioDomain"], path: "Sources/Presentation/RiffvelioUI"),

        // Tests
        .testTarget(name: "RiffvelioTests", dependencies: [
            "AppState", "AudioSupport", "CollectionFeature", "HistoryFeature", "ProfileFeature",
            "HomeFeature", "MusicUI", "RiffvelioData", "RiffvelioDomain", "RiffvelioNetwork",
            "RiffvelioPlayback", "RiffvelioUI", "SearchFeature", "SettingsFeature", "SidebarFeature"
        ])
    ],
    swiftLanguageModes: [.v5]
)

for target in package.targets where target.name != "RiffvelioLocalization" {
    target.dependencies.append("RiffvelioLocalization")
}

for target in package.targets where target.name != "RiffvelioDiagnostics" && target.name != "RiffvelioLocalization" {
    target.dependencies.append("RiffvelioDiagnostics")
}

for target in package.targets {
    target.swiftSettings = (target.swiftSettings ?? []) + [.unsafeFlags(["-warnings-as-errors"])]
}
