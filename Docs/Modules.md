# Зависимости модулей Riffvelio

Стрелка идёт от модуля к его прямой зависимости. Пунктиром показаны зависимости тестов.

```mermaid
flowchart LR
    subgraph group0["App"]
        Riffvelio
    end
    subgraph group1["Audio"]
        AudioSupport
        RiffvelioPlayback
    end
    subgraph group2["Data"]
        RiffvelioData
        RiffvelioNetwork
    end
    subgraph group3["Domain"]
        RiffvelioDomain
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
        RiffvelioUI
    end
    subgraph group11["Tests"]
        RiffvelioTests
    end
    Riffvelio --> AlbumFeature
    Riffvelio --> AlbumsFeature
    Riffvelio --> AppState
    Riffvelio --> ArtistFeature
    Riffvelio --> ArtistsFeature
    Riffvelio --> DialogsFeature
    Riffvelio --> FavoritesFeature
    Riffvelio --> HomeFeature
    Riffvelio --> InspectorFeature
    Riffvelio --> LyricsFeature
    Riffvelio --> NavigationFeature
    Riffvelio --> PlayerFeature
    Riffvelio --> PlaylistFeature
    Riffvelio --> PlaylistsFeature
    Riffvelio --> ProfileFeature
    Riffvelio --> ReplaysFeature
    Riffvelio --> RiffvelioData
    Riffvelio --> RiffvelioUI
    Riffvelio --> SearchFeature
    Riffvelio --> SettingsFeature
    Riffvelio --> SidebarFeature
    Riffvelio --> TracksFeature
    RiffvelioPlayback --> AudioSupport
    RiffvelioPlayback --> RiffvelioDomain
    RiffvelioData --> AudioSupport
    RiffvelioData --> RiffvelioDomain
    RiffvelioData --> RiffvelioNetwork
    RiffvelioNetwork --> RiffvelioDomain
    AlbumsFeature --> CatalogFeature
    AlbumsFeature --> RiffvelioDomain
    ArtistsFeature --> CatalogFeature
    ArtistsFeature --> RiffvelioDomain
    PlaylistsFeature --> AppState
    PlaylistsFeature --> CatalogFeature
    PlaylistsFeature --> RiffvelioDomain
    PlaylistsFeature --> RiffvelioUI
    CatalogFeature --> AppState
    CatalogFeature --> MusicUI
    CatalogFeature --> RiffvelioDomain
    CatalogFeature --> RiffvelioUI
    CatalogFeature --> WelcomeFeature
    AlbumFeature --> CollectionFeature
    AlbumFeature --> RiffvelioDomain
    AlbumFeature --> RiffvelioUI
    ArtistFeature --> AppState
    ArtistFeature --> CollectionFeature
    ArtistFeature --> MusicUI
    ArtistFeature --> RiffvelioDomain
    ArtistFeature --> RiffvelioUI
    FavoritesFeature --> CollectionFeature
    FavoritesFeature --> RiffvelioDomain
    FavoritesFeature --> RiffvelioUI
    PlaylistFeature --> CollectionFeature
    PlaylistFeature --> RiffvelioDomain
    PlaylistFeature --> RiffvelioUI
    ReplaysFeature --> CollectionFeature
    ReplaysFeature --> RiffvelioDomain
    ReplaysFeature --> RiffvelioUI
    CollectionFeature --> AppState
    CollectionFeature --> MusicUI
    CollectionFeature --> RiffvelioDomain
    CollectionFeature --> RiffvelioPlayback
    CollectionFeature --> RiffvelioUI
    CollectionFeature --> WelcomeFeature
    TracksFeature --> CollectionFeature
    TracksFeature --> RiffvelioDomain
    TracksFeature --> RiffvelioUI
    HistoryFeature --> AppState
    HistoryFeature --> MusicUI
    HistoryFeature --> RiffvelioDomain
    HistoryFeature --> RiffvelioUI
    ProfileFeature --> AppState
    ProfileFeature --> HistoryFeature
    ProfileFeature --> MusicUI
    ProfileFeature --> RiffvelioDomain
    ProfileFeature --> RiffvelioUI
    HomeFeature --> AppState
    HomeFeature --> MusicUI
    HomeFeature --> RiffvelioDomain
    HomeFeature --> RiffvelioUI
    HomeFeature --> WelcomeFeature
    SearchFeature --> AppState
    SearchFeature --> CollectionFeature
    SearchFeature --> MusicUI
    SearchFeature --> RiffvelioDomain
    WelcomeFeature --> AppState
    WelcomeFeature --> RiffvelioUI
    DialogsFeature --> AppState
    DialogsFeature --> RiffvelioUI
    SidebarFeature --> AppState
    SidebarFeature --> MusicUI
    SidebarFeature --> RiffvelioDomain
    SidebarFeature --> RiffvelioUI
    NavigationFeature --> AppState
    NavigationFeature --> RiffvelioUI
    PlayerFeature --> AppState
    PlayerFeature --> MusicUI
    PlayerFeature --> RiffvelioDomain
    PlayerFeature --> RiffvelioPlayback
    PlayerFeature --> RiffvelioUI
    InspectorFeature --> AppState
    InspectorFeature --> NowPlayingFeature
    InspectorFeature --> QueueFeature
    InspectorFeature --> RiffvelioDomain
    InspectorFeature --> RiffvelioPlayback
    InspectorFeature --> RiffvelioUI
    LyricsFeature --> AppState
    LyricsFeature --> RiffvelioDomain
    LyricsFeature --> RiffvelioPlayback
    LyricsFeature --> RiffvelioUI
    NowPlayingFeature --> AppState
    NowPlayingFeature --> MusicUI
    NowPlayingFeature --> RiffvelioDomain
    NowPlayingFeature --> RiffvelioUI
    QueueFeature --> MusicUI
    QueueFeature --> RiffvelioDomain
    QueueFeature --> RiffvelioPlayback
    QueueFeature --> RiffvelioUI
    CrossfadeSettingsFeature --> AppState
    CrossfadeSettingsFeature --> SettingsUI
    CrossfadeSettingsFeature --> RiffvelioPlayback
    CrossfadeSettingsFeature --> RiffvelioUI
    DeveloperSettingsFeature --> AppState
    DeveloperSettingsFeature --> MusicUI
    DeveloperSettingsFeature --> RiffvelioUI
    DeveloperSettingsFeature --> SettingsUI
    LibrarySettingsFeature --> AppState
    LibrarySettingsFeature --> RiffvelioDomain
    LibrarySettingsFeature --> RiffvelioUI
    LibrarySettingsFeature --> SettingsUI
    RecommendationSettingsFeature --> AppState
    RecommendationSettingsFeature --> RiffvelioDomain
    RecommendationSettingsFeature --> RiffvelioUI
    RecommendationSettingsFeature --> SettingsUI
    SettingsFeature --> AppState
    SettingsFeature --> CrossfadeSettingsFeature
    SettingsFeature --> DeveloperSettingsFeature
    SettingsFeature --> LibrarySettingsFeature
    SettingsFeature --> RecommendationSettingsFeature
    SettingsFeature --> RiffvelioDomain
    SettingsFeature --> RiffvelioUI
    SettingsFeature --> StorageSettingsFeature
    SettingsUI --> RiffvelioUI
    StorageSettingsFeature --> AppState
    StorageSettingsFeature --> RiffvelioDomain
    StorageSettingsFeature --> RiffvelioUI
    StorageSettingsFeature --> SettingsUI
    AppState --> RiffvelioDomain
    AppState --> RiffvelioPlayback
    MusicUI --> AppState
    MusicUI --> RiffvelioDomain
    MusicUI --> RiffvelioUI
    RiffvelioTests -.-> AppState
    RiffvelioTests -.-> AudioSupport
    RiffvelioTests -.-> CollectionFeature
    RiffvelioTests -.-> HistoryFeature
    RiffvelioTests -.-> HomeFeature
    RiffvelioTests -.-> MusicUI
    RiffvelioTests -.-> ProfileFeature
    RiffvelioTests -.-> RiffvelioData
    RiffvelioTests -.-> RiffvelioDomain
    RiffvelioTests -.-> RiffvelioNetwork
    RiffvelioTests -.-> RiffvelioPlayback
    RiffvelioTests -.-> SearchFeature
    RiffvelioTests -.-> SettingsFeature
    RiffvelioTests -.-> SidebarFeature
```
