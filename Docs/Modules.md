# Зависимости модулей Riff

Стрелка идёт от модуля к его прямой зависимости. Пунктиром показаны зависимости тестов.

```mermaid
flowchart LR
    subgraph group0["App"]
        Riff
    end
    subgraph group1["Audio"]
        AudioSupport
        RiffPlayback
    end
    subgraph group2["Data"]
        RiffData
        RiffNetwork
    end
    subgraph group3["Domain"]
        RiffDomain
    end
    subgraph group4["Feature / Catalog"]
        AlbumsFeature
        ArtistsFeature
        CatalogFeature
        PlaylistsFeature
    end
    subgraph group5["Feature / Collection"]
        AlbumFeature
        ArtistFeature
        CollectionFeature
        FavoritesFeature
        PlaylistFeature
        ReplaysFeature
        TracksFeature
    end
    subgraph group6["Feature"]
        HistoryFeature
        HomeFeature
        ProfileFeature
        SearchFeature
        WelcomeFeature
    end
    subgraph group7["Feature / Navigation"]
        DialogsFeature
        NavigationFeature
        SidebarFeature
    end
    subgraph group8["Feature / Player"]
        InspectorFeature
        LyricsFeature
        NowPlayingFeature
        PlayerFeature
        QueueFeature
    end
    subgraph group9["Feature / Settings"]
        CrossfadeSettingsFeature
        DeveloperSettingsFeature
        LibrarySettingsFeature
        RecommendationSettingsFeature
        SettingsFeature
        SettingsUI
        StorageSettingsFeature
    end
    subgraph group10["Presentation"]
        AppState
        MusicUI
        RiffUI
    end
    subgraph group11["Tests"]
        RiffTests
    end
    Riff --> AlbumFeature
    Riff --> AlbumsFeature
    Riff --> AppState
    Riff --> ArtistFeature
    Riff --> ArtistsFeature
    Riff --> DialogsFeature
    Riff --> FavoritesFeature
    Riff --> HomeFeature
    Riff --> InspectorFeature
    Riff --> LyricsFeature
    Riff --> NavigationFeature
    Riff --> PlayerFeature
    Riff --> PlaylistFeature
    Riff --> PlaylistsFeature
    Riff --> ProfileFeature
    Riff --> ReplaysFeature
    Riff --> RiffData
    Riff --> RiffUI
    Riff --> SearchFeature
    Riff --> SettingsFeature
    Riff --> SidebarFeature
    Riff --> TracksFeature
    RiffPlayback --> AudioSupport
    RiffPlayback --> RiffDomain
    RiffData --> AudioSupport
    RiffData --> RiffDomain
    RiffData --> RiffNetwork
    RiffNetwork --> RiffDomain
    AlbumsFeature --> CatalogFeature
    AlbumsFeature --> RiffDomain
    ArtistsFeature --> CatalogFeature
    ArtistsFeature --> RiffDomain
    PlaylistsFeature --> AppState
    PlaylistsFeature --> CatalogFeature
    PlaylistsFeature --> RiffDomain
    PlaylistsFeature --> RiffUI
    CatalogFeature --> AppState
    CatalogFeature --> MusicUI
    CatalogFeature --> RiffDomain
    CatalogFeature --> RiffUI
    CatalogFeature --> WelcomeFeature
    AlbumFeature --> CollectionFeature
    AlbumFeature --> RiffDomain
    AlbumFeature --> RiffUI
    ArtistFeature --> AppState
    ArtistFeature --> CollectionFeature
    ArtistFeature --> MusicUI
    ArtistFeature --> RiffDomain
    ArtistFeature --> RiffUI
    FavoritesFeature --> CollectionFeature
    FavoritesFeature --> RiffDomain
    FavoritesFeature --> RiffUI
    PlaylistFeature --> CollectionFeature
    PlaylistFeature --> RiffDomain
    PlaylistFeature --> RiffUI
    ReplaysFeature --> CollectionFeature
    ReplaysFeature --> RiffDomain
    ReplaysFeature --> RiffUI
    CollectionFeature --> AppState
    CollectionFeature --> MusicUI
    CollectionFeature --> RiffDomain
    CollectionFeature --> RiffPlayback
    CollectionFeature --> RiffUI
    CollectionFeature --> WelcomeFeature
    TracksFeature --> CollectionFeature
    TracksFeature --> RiffDomain
    TracksFeature --> RiffUI
    HistoryFeature --> AppState
    HistoryFeature --> MusicUI
    HistoryFeature --> RiffDomain
    HistoryFeature --> RiffUI
    ProfileFeature --> AppState
    ProfileFeature --> HistoryFeature
    ProfileFeature --> MusicUI
    ProfileFeature --> RiffDomain
    ProfileFeature --> RiffUI
    HomeFeature --> AppState
    HomeFeature --> MusicUI
    HomeFeature --> RiffDomain
    HomeFeature --> RiffUI
    HomeFeature --> WelcomeFeature
    SearchFeature --> AppState
    SearchFeature --> CollectionFeature
    SearchFeature --> MusicUI
    SearchFeature --> RiffDomain
    WelcomeFeature --> AppState
    WelcomeFeature --> RiffUI
    DialogsFeature --> AppState
    DialogsFeature --> RiffUI
    SidebarFeature --> AppState
    SidebarFeature --> MusicUI
    SidebarFeature --> RiffDomain
    SidebarFeature --> RiffUI
    NavigationFeature --> AppState
    NavigationFeature --> RiffUI
    PlayerFeature --> AppState
    PlayerFeature --> MusicUI
    PlayerFeature --> RiffDomain
    PlayerFeature --> RiffPlayback
    PlayerFeature --> RiffUI
    InspectorFeature --> AppState
    InspectorFeature --> NowPlayingFeature
    InspectorFeature --> QueueFeature
    InspectorFeature --> RiffDomain
    InspectorFeature --> RiffPlayback
    InspectorFeature --> RiffUI
    LyricsFeature --> AppState
    LyricsFeature --> RiffDomain
    LyricsFeature --> RiffPlayback
    LyricsFeature --> RiffUI
    NowPlayingFeature --> AppState
    NowPlayingFeature --> MusicUI
    NowPlayingFeature --> RiffDomain
    NowPlayingFeature --> RiffUI
    QueueFeature --> MusicUI
    QueueFeature --> RiffDomain
    QueueFeature --> RiffPlayback
    QueueFeature --> RiffUI
    CrossfadeSettingsFeature --> AppState
    CrossfadeSettingsFeature --> SettingsUI
    CrossfadeSettingsFeature --> RiffPlayback
    CrossfadeSettingsFeature --> RiffUI
    DeveloperSettingsFeature --> AppState
    DeveloperSettingsFeature --> MusicUI
    DeveloperSettingsFeature --> RiffUI
    DeveloperSettingsFeature --> SettingsUI
    LibrarySettingsFeature --> AppState
    LibrarySettingsFeature --> RiffDomain
    LibrarySettingsFeature --> RiffUI
    LibrarySettingsFeature --> SettingsUI
    RecommendationSettingsFeature --> AppState
    RecommendationSettingsFeature --> RiffDomain
    RecommendationSettingsFeature --> RiffUI
    RecommendationSettingsFeature --> SettingsUI
    SettingsFeature --> AppState
    SettingsFeature --> CrossfadeSettingsFeature
    SettingsFeature --> DeveloperSettingsFeature
    SettingsFeature --> LibrarySettingsFeature
    SettingsFeature --> RecommendationSettingsFeature
    SettingsFeature --> RiffDomain
    SettingsFeature --> RiffUI
    SettingsFeature --> StorageSettingsFeature
    SettingsUI --> RiffUI
    StorageSettingsFeature --> AppState
    StorageSettingsFeature --> RiffDomain
    StorageSettingsFeature --> RiffUI
    StorageSettingsFeature --> SettingsUI
    AppState --> RiffDomain
    AppState --> RiffPlayback
    MusicUI --> AppState
    MusicUI --> RiffDomain
    MusicUI --> RiffUI
    RiffTests -.-> AppState
    RiffTests -.-> AudioSupport
    RiffTests -.-> CollectionFeature
    RiffTests -.-> HistoryFeature
    RiffTests -.-> HomeFeature
    RiffTests -.-> MusicUI
    RiffTests -.-> ProfileFeature
    RiffTests -.-> RiffData
    RiffTests -.-> RiffDomain
    RiffTests -.-> RiffNetwork
    RiffTests -.-> RiffPlayback
    RiffTests -.-> SearchFeature
    RiffTests -.-> SettingsFeature
    RiffTests -.-> SidebarFeature
```
