import AppKit
import MediaPlayer

/// Claim system controls only once playback starts. Merely launching Riffvelio or
/// appending to a paused queue should leave any other media session alone.
@MainActor
final class PlayerRemote {
    private var handlers: [(MPRemoteCommand, Any)] = []
    private var artworkPath: URL?
    private var artwork: MPMediaItemArtwork?

    private func register(_ player: Player) {
        let center = MPRemoteCommandCenter.shared()
        func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Player, MPRemoteCommandEvent) -> Void) {
            command.isEnabled = true
            let token = command.addTarget { [weak player] event in
                guard let player else { return .noSuchContent }
                Task { @MainActor in action(player, event) }
                return .success
            }
            handlers.append((command, token))
        }
        bind(center.playCommand) { player, _ in player.resume() }
        bind(center.pauseCommand) { player, _ in player.pause() }
        bind(center.togglePlayPauseCommand) { player, _ in player.toggle() }
        bind(center.nextTrackCommand) { player, _ in player.next() }
        bind(center.previousTrackCommand) { player, _ in player.previous() }
        bind(center.changePlaybackPositionCommand) { player, event in
            if let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime {
                player.seek(position)
            }
        }
    }

    func publish(_ player: Player) {
        guard let track = player.current else { clear(); return }
        if handlers.isEmpty {
            guard player.playing else { return }
            register(player)
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: player.playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: player.index,
            MPNowPlayingInfoPropertyPlaybackQueueCount: player.queue.count,
            MPNowPlayingInfoPropertyExternalContentIdentifier: track.id
        ]
        let cover = player.artworkURL(track)
        if cover != artworkPath {
            artworkPath = cover
            artwork = nil
            if let cover, let image = NSImage(contentsOf: cover) {
                artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            }
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = player.playing ? .playing : .paused
    }

    func clear() {
        guard !handlers.isEmpty else { return }
        for (command, token) in handlers { command.removeTarget(token) }
        handlers.removeAll()
        artwork = nil
        artworkPath = nil
        let center = MPNowPlayingInfoCenter.default()
        center.playbackState = .stopped
        center.nowPlayingInfo = nil
    }
}
