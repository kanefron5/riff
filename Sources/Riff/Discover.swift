import SwiftUI

struct Discover: View {
    @Environment(Store.self) var store
    private var catalog: Catalog { store.catalog }
    private var shortcuts: [Page] {
        var list = [Page]()
        func append(_ page: Page) { if !list.contains(page) { list.append(page) } }
        if let recent = store.listens.first, let t = catalog.byID[recent.trackID] { append(.album(t.albumKey)) }
        append(.favorites)
        for p in catalog.playlists.prefix(3) { append(.playlist(p.id)) }
        if catalog.tracks.isEmpty { append(.tracks); append(.history); append(.settings) }
        for i in 0..<4 {
            if i < catalog.albumKeys.count { append(.album(catalog.albumKeys[i])) }
            if i < catalog.artistNames.count { append(.artist(catalog.artistNames[i])) }
        }
        append(.tracks)
        if !store.listens.isEmpty { append(.replays) }
        return Array(list.prefix(8))
    }

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = geo.size.width < 600 ? 22 : 40
            let cols = geo.size.width > 860 ? 4 : 2
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach([Page.home, .tracks, .albums, .artists, .playlists]) { page in
                                Chip(title: page == .home ? "Все" : page == .tracks ? "Треки" : page.name, active: page == store.page) { store.go(page) }
                            }
                        }
                    }.scrollIndicators(.hidden).padding(.bottom, 16)
                    if store.page == .home {
                        if store.recommendations {
                            GreenButton(title: "Моя волна", icon: "waveform") { store.player.wave() }
                                .padding(.bottom, 16)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), spacing: 8) {
                            ForEach(shortcuts) { page in QuickLink(page: page) }
                        }
                        if let first = catalog.tracks.first {
                            Feature(track: first, width: geo.size.width - 2*inset).padding(.top, 32)
                            if !catalog.albums.isEmpty {
                                section("Недавно добавленные альбомы", page: .albums)
                                cards(catalog.albumKeys.prefix(5).map { Page.album($0) }, width: geo.size.width - inset * 2, singleRow: true)
                            }
                            if !catalog.artists.isEmpty {
                                section("Исполнители", page: .artists)
                                cards(catalog.artistNames.prefix(5).map { Page.artist($0) }, width: geo.size.width - inset * 2, singleRow: true)
                            }
                        } else {
                            Welcome().padding(.top, 24)
                        }
                    } else {
                        HStack {
                            Text(store.page.name).font(.system(size: 28, weight: .bold))
                            Spacer()
                            if store.page == .playlists {
                                Glyph("plus", "Новый плейлист", background: .raised) { store.dialog = .newPlaylist([]) }
                            }
                        }.padding(.vertical, 16)
                        if !catalog.tracks.isEmpty || store.page == .playlists {
                            cards(pages, width: geo.size.width - inset * 2)
                        } else { Welcome() }
                    }
                }
                .padding(.horizontal, inset).padding(.top, 20).padding(.bottom, 44)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(alignment: .top) {
                LinearGradient(colors: [Color(hex: 0x242424), .paneRI], startPoint: .top, endPoint: .bottom).frame(height: 236)
            }
        }
    }

    var pages: [Page] {
        switch store.page {
        case .artists: return catalog.artistNames.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { .artist($0) }
        case .albums: return catalog.albumKeys.map { .album($0) }
        default: return [.favorites, .replays] + catalog.playlists.map { .playlist($0.id) }
        }
    }

    func section(_ title: String, page: Page) -> some View {
        Button { store.go(page) } label: {
            Text(title).font(.system(size: 23, weight: .bold)).lineLimit(1)
        }.padding(.top, 30).padding(.bottom, 10)
    }

    func cards(_ pages: [Page], width: CGFloat, singleRow: Bool = false) -> some View {
        let n = max(2, Int(width / 168))
        let size = max(65, (width - 16 * CGFloat(n-1)) / CGFloat(n))
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: n), alignment: .leading, spacing: 22) {
            ForEach(singleRow ? Array(pages.prefix(n)) : pages) { page in
                Button { store.go(page) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Cover(page: page, size: size).shadow(color: .black.opacity(0.35), radius: 8).padding(.bottom, 6)
                        Text(catalog.title(page)).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        if case .album(let key) = page {
                            Text(catalog.albums[key]?.first?.creditedArtist ?? "").lineLimit(1).foregroundStyle(Color.muted)
                        } else { Text(page.kind).foregroundStyle(Color.muted) }
                    }.frame(width: size, alignment: .leading)
                }.buttonStyle(HoverButton())
            }
        }
    }
}

struct QuickLink: View {
    @Environment(Store.self) var store
    let page: Page
    var body: some View {
        Button { store.go(page) } label: {
            HStack(spacing: 8) {
                Cover(page: page, size: 48)
                Text(store.catalog.title(page)).font(.system(size: 14, weight: .bold)).lineLimit(2)
                Spacer(minLength: 4)
            }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 48)
        }.buttonStyle(HoverButton(base: .white.opacity(0.095), radius: 4, light: 0.13))
    }
}

struct Feature: View {
    @Environment(Store.self) var store
    let track: Track
    var width: CGFloat
    var body: some View {
        let artist = store.albumArtistsOnly ? track.creditedArtist : (track.artists.first ?? track.artist)
        let album = store.catalog.items(.album(track.albumKey))
        let now = album.contains(where: { $0.id == store.currentID })
        VStack(alignment: .leading, spacing: 20) {
            Button { store.go(.artist(artist)) } label: {
                HStack(spacing: 12) {
                    Art(key: track.artwork, size: 48, artist: true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Недавно добавлено").font(.system(size: 12)).foregroundStyle(Color.muted)
                        Text(artist).font(.system(size: 24, weight: .bold)).lineLimit(1)
                    }
                }
            }
            HStack(spacing: 16) {
                Button { store.go(.album(track.albumKey)) } label: {
                    Art(key: track.artwork, size: max(115, min(220, width * 0.36))).shadow(color: .black.opacity(0.6), radius: 16)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text((album.count > 1 ? "Альбом" : "Сингл") + " • " + track.artist)
                        .foregroundStyle(Color.muted).lineLimit(1)
                    Button { store.go(.album(track.albumKey)) } label: {
                        Text(track.album).font(.system(size: 24, weight: .bold)).lineLimit(2)
                    }
                    HStack(spacing: 18) {
                        PlayButton(playing: now && store.isPlaying, side: 32, light: true) {
                            if now { store.player.toggle() } else { store.player.play(album, at: 0) }
                        }
                        FavoriteButton(track: track, size: 21)
                    }.padding(.top, 8)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Welcome: View {
    @Environment(Store.self) var store
    var body: some View {
        let scanning = !store.scans.isEmpty
        let fresh = store.sources.isEmpty
        VStack(spacing: 12) {
            Vinyl().frame(width: 212, height: 156).padding(.bottom, 5)
            Text(scanning ? "Сканируем папки" : fresh ? "Ваша музыка на этом Mac" : "Пока нет треков")
                .font(.system(size: 25, weight: .bold)).multilineTextAlignment(.center)
            Text(scanning ? "Обработано файлов: \(store.scans.values.reduce(0,+))" : fresh
                ? "Выберите папки на Mac или внешнем диске. Треки, альбомы и исполнители появятся здесь."
                : "Проверьте доступность папок и добавьте файлы с музыкой.")
                .frame(maxWidth: 350).lineSpacing(3).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            GreenButton(title: fresh ? "Добавить папку" : "Папки с музыкой", icon: "folder.badge.plus") {
                if fresh { store.pickFolder() } else { store.go(.settings) }
            }.padding(.top, 9)
        }.frame(maxWidth: .infinity).padding(.vertical, 8)
    }
}

// Vector illustration for an empty library. The grooves stay crisp on Retina displays.
struct Vinyl: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5)
                .fill(LinearGradient(colors: [Color(hex: 0x8559ff), Color(hex: 0x30176e)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 124, height: 124).rotationEffect(.degrees(-14)).offset(x: -27)
            ZStack {
                Circle().fill(AngularGradient(colors: [Color(hex: 0x171719), Color(hex: 0x53545b), .black, Color(hex: 0x151519), Color(hex: 0x4a4b51), .black, Color(hex: 0x171719)], center: .center))
                ForEach(0..<15, id: \.self) { i in
                    Circle().stroke(Color.white.opacity(i % 4 == 0 ? 0.20 : 0.10), lineWidth: 0.7)
                        .padding(CGFloat(i)*2.65 + 1)
                }
                Circle().fill(Color.greenRI).frame(width: 44, height: 44)
                Circle().fill(Color.paneRI).frame(width: 8, height: 8)
            }.frame(width: 130, height: 130).offset(x: 28, y: 1)
            ZStack {
                RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: [Color(hex: 0xbaf9d8), Color(hex: 0x2ad879)], startPoint: .topLeading, endPoint: .bottomTrailing))
                HStack(spacing: 4) {
                    ForEach([22, 38, 64, 48, 30, 52, 34, 20], id: \.self) { n in
                        Capsule().fill(.black).frame(width: 6, height: CGFloat(n))
                    }
                }
            }.frame(width: 116, height: 116).rotationEffect(.degrees(4)).offset(x: -40, y: 8)
        }.shadow(color: .black.opacity(0.4), radius: 10, y: 6)
    }
}
