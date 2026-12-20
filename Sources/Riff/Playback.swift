import SwiftUI

private struct PlaybackTitle: View {
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0

    var body: some View {
        let label = Text(verbatim: title).font(.system(size: 14, weight: .medium)).lineLimit(1)
        ViewThatFits(in: .horizontal) {
            label.fixedSize()
            if !reduceMotion {
                label.hidden().overlay {
                    GeometryReader { bounds in
                        let distance = max(0, textWidth - bounds.size.width)
                        label.fixedSize()
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                            .keyframeAnimator(initialValue: CGFloat.zero, repeating: distance > 0) { content, offset in
                                content.offset(x: offset)
                            } keyframes: { _ in
                                LinearKeyframe(0, duration: 1.5)
                                LinearKeyframe(-distance, duration: distance / 30)
                                LinearKeyframe(-distance, duration: 1.5)
                                MoveKeyframe(0)
                            }
                            .id(distance)
                    }
                    .clipped()
                }
            } else {
                label
            }
        }
        .accessibilityLabel(Text(verbatim: title))
    }
}

struct PlaybackBar: View {
    @Environment(Store.self) var store
    @ObservedObject var player: Player
    var body: some View {
        GeometryReader { geo in
            let side = min(370, geo.size.width * 0.30)
            HStack(spacing: 0) {
                current.frame(width: side, alignment: .leading)
                transport.frame(maxWidth: .infinity)
                options.frame(width: side, alignment: .trailing)
            }.frame(height: 88)
        }
        .onChange(of: player.current?.id, initial: true) { _, value in store.currentID = value }
        .onChange(of: player.willResume, initial: true) { _, value in store.isPlaying = value }
    }

    @ViewBuilder var current: some View {
        if let track = player.current {
            HStack(spacing: 12) {
                Button { store.show(.nowPlaying) } label: { Art(key: track.artwork, size: 56) }
                VStack(alignment: .leading, spacing: 3) {
                    Button { store.go(.album(track.albumKey)) } label: {
                        PlaybackTitle(title: track.title).id(track.id)
                    }.help(track.title)
                    if player.waiting {
                        Button { store.go(.settings) } label: {
                            Text(player.willResume ? "Ждём подключения диска" : "Диск недоступен")
                                .font(.system(size: 12)).foregroundStyle(.orange).lineLimit(1)
                        }
                    } else if player.loading {
                        Text("Загрузка…").font(.system(size: 12)).foregroundStyle(Color.muted)
                    } else {
                        ArtistLine(track: track).font(.system(size: 12))
                    }
                }
                FavoriteButton(track: track, size: 16)
            }.padding(.leading, 16).padding(.trailing, 6)
                .contextMenu { TrackActions(track: track) }
        } else {
            Button { store.go(.tracks) } label: {
                HStack(spacing: 12) {
                    Art(key: nil, size: 56)
                    Text("Выберите трек").foregroundStyle(Color.muted)
                }.padding(.leading, 16)
            }
        }
    }

    var transport: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Glyph("shuffle", "Перемешать", active: player.shuffled) { player.toggleShuffle() }
                    .overlay(alignment: .bottom) { if player.shuffled { Circle().fill(Color.greenRI).frame(width: 4, height: 4) } }
                Glyph("backward.end.fill", "Предыдущий трек") { player.previous() }.disabled(player.current == nil)
                PlayButton(playing: player.willResume, side: 32, light: true) { store.togglePlayback() }
                    .padding(.horizontal, 4)
                Glyph("forward.end.fill", "Следующий трек") { player.next() }.disabled(player.current == nil)
                Glyph(player.repeatMode == .one ? "repeat.1" : "repeat",
                      player.repeatMode == .one ? "Повтор трека" : player.repeatMode == .all ? "Повтор очереди" : "Включить повтор",
                      active: player.repeatMode != .off) { player.cycleRepeat() }
                    .overlay(alignment: .bottom) {
                        if player.repeatMode != .off { Circle().fill(Color.greenRI).frame(width: 4, height: 4) }
                    }
            }
            HStack(spacing: 8) {
                Text(clockText(player.elapsed)).frame(minWidth: 34, alignment: .trailing)
                Scrubber(value: player.elapsed, maximum: player.duration, label: "Позиция") { player.seek($0) }
                Text(clockText(player.duration)).frame(minWidth: 34, alignment: .leading)
            }
            .font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.muted).frame(maxWidth: 585)
        }
    }

    var options: some View {
        HStack(spacing: 1) {
            Glyph("rectangle.stack", "Сейчас играет", side: 30, active: store.panel == .nowPlaying) { store.show(.nowPlaying) }
            Glyph("list.bullet", "Очередь", side: 30, active: store.panel == .queue) { store.show(.queue) }
            Glyph(player.volume == 0 ? "speaker.slash" : player.volume < 0.4 ? "speaker.wave.1" : "speaker.wave.2",
                  "Выключить или включить звук", side: 28) { player.toggleMute() }
            Scrubber(value: player.volume, maximum: 1, label: "Громкость") { player.volume = $0 }
                .frame(width: 92).padding(.trailing, 6)
            Glyph("arrow.up.left.and.arrow.down.right", "На весь экран", side: 30) { NSApp.keyWindow?.toggleFullScreen(nil) }
        }.padding(.trailing, 9)
    }
}

struct Scrubber: View {
    let value: Double
    let maximum: Double
    let label: String
    let set: (Double) -> Void
    @State private var hovered = false
    @State private var dragging: CGFloat?
    var body: some View {
        GeometryReader { geo in
            let fraction = dragging ?? (maximum > 0 ? max(0, min(1, value / maximum)) : 0)
            let x = geo.size.width * fraction
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.30)).frame(height: 4)
                Capsule().fill(hovered || dragging != nil ? Color.greenRI : .white).frame(width: x, height: 4)
                if hovered || dragging != nil { Circle().fill(.white).frame(width: 12, height: 12).offset(x: x-6) }
            }.frame(maxHeight: .infinity).contentShape(Rectangle()).onHover { hovered = $0 }
                .handCursor().gesture(DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let progress = min(1, max(0, gesture.location.x / max(1, geo.size.width)))
                        dragging = progress
                        if maximum == 1 { set(progress) }
                    }
                    .onEnded { _ in
                        if let dragging { set(dragging * maximum) }
                        dragging = nil
                    })
        }.frame(height: 16).accessibilityElement().accessibilityLabel(label)
            .accessibilityValue(maximum == 1 ? "\(Int(value*100))%" : clockText(value))
            .accessibilityAdjustableAction { direction in set(value + (direction == .increment ? 1 : -1) * (maximum == 1 ? 0.05 : 5)) }
    }
}

struct Inspector: View {
    @Environment(Store.self) var store
    let panel: Panel
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(panel == .queue ? "Очередь" : "Сейчас играет").bold().font(.system(size: 16))
                Spacer()
                Glyph("xmark", "Закрыть", size: 14) { store.show(panel) }
            }.padding(14)
            InspectorContent(player: store.player, panel: panel)
        }
    }
}

struct InspectorContent: View {
    @Environment(Store.self) var store
    @ObservedObject var player: Player
    let panel: Panel
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if let t = player.current {
                    if panel == .queue { queue }
                    else {
                        VStack(alignment: .leading, spacing: 12) {
                            Art(key: t.artwork, size: max(80,geo.size.width-32), radius: 8)
                            HStack {
                                Text(t.title).font(.system(size: 23, weight: .bold)).lineLimit(3)
                                Spacer()
                                FavoriteButton(track: t, size: 21)
                            }
                            ArtistLine(track: t).font(.system(size: 16))
                            Divider()
                            Button { store.go(.album(t.albumKey)) } label: {
                                Text(t.album).font(.system(size: 16, weight: .semibold)).multilineTextAlignment(.leading)
                            }
                            Text([t.genre, t.year > 0 ? String(t.year) : "", (t.path as NSString).pathExtension.uppercased()]
                                .filter { !$0.isEmpty }.joined(separator: " • ")).foregroundStyle(Color.muted)
                            if player.waiting { Text("Подключите диск, чтобы продолжить.").foregroundStyle(.orange) }
                            if let source = store.sources.first(where: { $0.id == t.sourceID }) {
                                Button { store.go(.settings) } label: {
                                    Label(source.name, systemImage: "externaldrive").foregroundStyle(Color.muted).lineLimit(2)
                                }
                            }
                            TrackListeningSummary(id: t.id)
                        }.padding(.horizontal, 16).padding(.bottom, 24)
                            .contextMenu { TrackActions(track: t) }
                    }
                } else {
                    Text(panel == .queue ? "Очередь пуста" : "Выберите трек").foregroundStyle(Color.muted).padding(.top, 44)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
    var queue: some View {
        ScrollViewReader { reader in
            LazyVStack(spacing: 2) {
                if let mode = player.mix {
                    HStack {
                        Image(systemName: "waveform")
                        Text(mode.title).bold()
                        Spacer()
                        Glyph("stop.circle", "Остановить подбор", size: 16) { player.stopForQueue() }
                    }.foregroundStyle(Color.greenRI).padding(8)
                }
                ForEach(player.queue.indices, id: \.self) { i in
                    let t = player.queue[i]
                    HStack(spacing: 8) {
                        Button { player.play(at: i) } label: {
                            HStack(spacing: 8) {
                                Art(key: t.artwork, size: 39)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(t.title).foregroundStyle(i == player.index ? Color.greenRI : .white)
                                    Text(t.artist).font(.system(size: 12)).foregroundStyle(Color.muted)
                                }.lineLimit(1)
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }
                        Glyph("xmark", "Убрать из очереди", size: 12, side: 22) { player.remove(at: i) }
                    }.padding(7).background(i == player.index ? .white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .id(i).contextMenu { TrackActions(track: t) }
                }
            }.padding(.horizontal, 7).onAppear { reader.scrollTo(player.index, anchor: .top) }
        }
    }
}

private struct TrackListeningSummary: View {
    @Environment(Store.self) var store
    let id: String
    var body: some View {
        let events = store.listens.filter { $0.trackID == id }
        if !events.isEmpty {
            Divider()
            Text("Прослушано").bold()
            Text("\(durationText(events.reduce(0) { $0 + $1.seconds })) • запусков \(events.count)").foregroundStyle(Color.muted)
        }
    }
}
