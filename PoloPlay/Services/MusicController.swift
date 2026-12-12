import Foundation
import MediaPlayer
import UIKit
import Combine

/// Apple Music (Müzik uygulaması) kontrolü: çalan şarkı, kontroller, kitaplık.
final class MusicController: ObservableObject {
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var artwork: UIImage?
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var position: TimeInterval = 0
    @Published private(set) var shuffleOn = false
    @Published private(set) var repeatMode: MPMusicRepeatMode = .none
    @Published private(set) var authorization: MPMediaLibraryAuthorizationStatus = MPMediaLibrary.authorizationStatus()

    @Published private(set) var playlists: [MPMediaPlaylist] = []
    @Published private(set) var recentSongs: [MPMediaItem] = []
    @Published private(set) var libraryLoaded = false

    var hasTrack: Bool { !title.isEmpty }
    var isAuthorized: Bool { authorization == .authorized }

    private let player = MPMusicPlayerController.systemMusicPlayer
    private var timer: Timer?
    private var lastArtworkID: MPMediaEntityPersistentID = 0

    init() {
        player.beginGeneratingPlaybackNotifications()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(stateChanged),
                       name: .MPMusicPlayerControllerNowPlayingItemDidChange, object: player)
        nc.addObserver(self, selector: #selector(stateChanged),
                       name: .MPMusicPlayerControllerPlaybackStateDidChange, object: player)
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        refresh()
    }

    deinit {
        timer?.invalidate()
        player.endGeneratingPlaybackNotifications()
    }

    func requestAccess() {
        MPMediaLibrary.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                self.authorization = status
                self.refresh()
                if status == .authorized { self.loadLibrary() }
            }
        }
    }

    @objc private func stateChanged() {
        DispatchQueue.main.async { self.refresh() }
    }

    func refresh() {
        isPlaying = player.playbackState == .playing
        shuffleOn = player.shuffleMode != .off
        repeatMode = player.repeatMode
        guard isAuthorized, let item = player.nowPlayingItem else {
            title = ""; artist = ""; album = ""; artwork = nil; duration = 0; position = 0
            lastArtworkID = 0
            return
        }
        title = item.title ?? "Bilinmeyen şarkı"
        artist = item.artist ?? ""
        album = item.albumTitle ?? ""
        duration = item.playbackDuration
        if item.persistentID != lastArtworkID {
            lastArtworkID = item.persistentID
            artwork = item.artwork?.image(at: CGSize(width: 400, height: 400))
        }
        tick()
    }

    private func tick() {
        let t = player.currentPlaybackTime
        if t.isFinite { position = max(0, min(t, duration > 0 ? duration : t)) }
        let playing = player.playbackState == .playing
        if playing != isPlaying { isPlaying = playing }
    }

    // MARK: Kontroller

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        player.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.refresh() }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func next() {
        player.skipToNextItem()
        refresh()
    }

    func previous() {
        if player.currentPlaybackTime > 4 {
            player.skipToBeginning()
        } else {
            player.skipToPreviousItem()
        }
        refresh()
    }

    func seek(to seconds: TimeInterval) {
        player.currentPlaybackTime = max(0, min(seconds, duration))
        position = player.currentPlaybackTime
    }

    func toggleShuffle() {
        player.shuffleMode = player.shuffleMode == .off ? .songs : .off
        shuffleOn = player.shuffleMode != .off
    }

    func cycleRepeat() {
        switch player.repeatMode {
        case .none, .default: player.repeatMode = .all
        case .all: player.repeatMode = .one
        default: player.repeatMode = .none
        }
        repeatMode = player.repeatMode
    }

    // MARK: Kitaplık

    func loadLibraryIfNeeded() {
        if isAuthorized && !libraryLoaded { loadLibrary() }
    }

    func loadLibrary() {
        DispatchQueue.global(qos: .userInitiated).async {
            let lists = (MPMediaQuery.playlists().collections as? [MPMediaPlaylist] ?? [])
                .filter { !$0.items.isEmpty }
                .sorted { ($0.name ?? "").localizedCompare($1.name ?? "") == .orderedAscending }
            let songs = (MPMediaQuery.songs().items ?? [])
                .sorted { $0.dateAdded > $1.dateAdded }
            let recent = Array(songs.prefix(60))
            DispatchQueue.main.async {
                self.playlists = lists
                self.recentSongs = recent
                self.libraryLoaded = true
            }
        }
    }

    func play(playlist: MPMediaPlaylist) {
        play(items: playlist.items, startAt: nil)
    }

    func play(items: [MPMediaItem], startAt: MPMediaItem?) {
        guard !items.isEmpty else { return }
        player.setQueue(with: MPMediaItemCollection(items: items))
        if let startAt { player.nowPlayingItem = startAt }
        play()
    }

    /// Şarkı adı / sanatçı / albüm araması (kitaplıkta)
    func searchSongs(_ term: String, limit: Int = 80) -> [MPMediaItem] {
        let q = term.trimmingCharacters(in: .whitespaces)
        guard isAuthorized, q.count >= 2 else { return [] }
        var seen = Set<MPMediaEntityPersistentID>()
        var result: [MPMediaItem] = []
        for property in [MPMediaItemPropertyTitle, MPMediaItemPropertyArtist, MPMediaItemPropertyAlbumTitle] {
            let query = MPMediaQuery.songs()
            query.addFilterPredicate(MPMediaPropertyPredicate(value: q, forProperty: property, comparisonType: .contains))
            for item in query.items ?? [] where !seen.contains(item.persistentID) {
                seen.insert(item.persistentID)
                result.append(item)
                if result.count >= limit { return result }
            }
        }
        return result
    }

    /// Sesli komut: "Tarkan çal", "Yolculuk listesini çal"
    /// Önce çalma listesi, sonra sanatçı, şarkı ve albüm aranır. Bulursa çalar.
    @discardableResult
    func playBest(matching term: String) -> String? {
        guard isAuthorized else { return nil }
        let folded = TR.fold(term)
        let lists = MPMediaQuery.playlists().collections as? [MPMediaPlaylist] ?? []
        if let list = lists.first(where: { TR.fold($0.name ?? "") == folded })
            ?? lists.first(where: { !$0.items.isEmpty && TR.fold($0.name ?? "").contains(folded) }) {
            play(playlist: list)
            return list.name
        }
        for property in [MPMediaItemPropertyArtist, MPMediaItemPropertyTitle, MPMediaItemPropertyAlbumTitle] {
            let query = MPMediaQuery.songs()
            query.addFilterPredicate(MPMediaPropertyPredicate(value: term, forProperty: property, comparisonType: .contains))
            var items = query.items ?? []
            if items.isEmpty {
                // Türkçe karakter farkı: kitaplığı sadeleştirerek tara
                items = (MPMediaQuery.songs().items ?? []).filter { item in
                    let value: String?
                    switch property {
                    case MPMediaItemPropertyArtist: value = item.artist
                    case MPMediaItemPropertyTitle: value = item.title
                    default: value = item.albumTitle
                    }
                    return TR.fold(value ?? "").contains(folded)
                }
            }
            if !items.isEmpty {
                if property == MPMediaItemPropertyArtist { player.shuffleMode = .songs }
                play(items: items, startAt: nil)
                switch property {
                case MPMediaItemPropertyArtist: return items.first?.artist ?? term
                case MPMediaItemPropertyTitle: return items.first?.title ?? term
                default: return items.first?.albumTitle ?? term
                }
            }
        }
        return nil
    }
}
