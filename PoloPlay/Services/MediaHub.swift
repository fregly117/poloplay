import SwiftUI
import UIKit
import Combine

/// Müzik kaynağı
enum MediaSource: String, CaseIterable, Identifiable {
    case appleMusic, spotify, youtubeMusic, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        case .youtubeMusic: return "YouTube Music"
        case .other: return "Diğer"
        }
    }

    var icon: String {
        switch self {
        case .appleMusic: return "music.note"
        case .spotify: return "dot.radiowaves.left.and.right"
        case .youtubeMusic: return "play.fill"
        case .other: return "headphones"
        }
    }

    var colors: [Color] {
        switch self {
        case .appleMusic: return [Color(light: 0xFF5E7E, dark: 0xFF5E7E), PP.pink]
        case .spotify: return [Color(light: 0x3BE477, dark: 0x3BE477), Color(light: 0x1DB954, dark: 0x1DB954)]
        case .youtubeMusic: return [Color(light: 0xFF4E45, dark: 0xFF4E45), Color(light: 0xE00000, dark: 0xE00000)]
        case .other: return [Color(light: 0x8A8D94, dark: 0xB4B7BE), Color(light: 0x6A6D74, dark: 0x9A9DA4)]
        }
    }

    var appURL: URL? {
        switch self {
        case .appleMusic: return URL(string: "music://")
        case .spotify: return URL(string: "spotify://")
        case .youtubeMusic: return URL(string: "youtubemusic://")
        case .other: return nil
        }
    }
}

/// Her medya uygulamasını (Spotify, YouTube Music, podcast…) kontrol eden köprü:
/// iOS Kısayollar'daki "Oynat/Duraklat", "İleri Atla", "Geri Atla" eylemleri hangi uygulama çalıyorsa onu kontrol eder.
enum MediaKeys {
    enum Key: String {
        case playPause = "PP Oynat"
        case next = "PP Sonraki"
        case previous = "PP Onceki"
    }

    static func send(_ key: Key) {
        var comps = URLComponents()
        comps.scheme = "shortcuts"
        comps.host = "x-callback-url"
        comps.path = "/run-shortcut"
        comps.queryItems = [
            URLQueryItem(name: "name", value: key.rawValue),
            URLQueryItem(name: "x-success", value: "poloplay://geri"),
            URLQueryItem(name: "x-cancel", value: "poloplay://geri"),
            URLQueryItem(name: "x-error", value: "poloplay://geri")
        ]
        if let url = comps.url { UIApplication.shared.open(url) }
    }
}

/// Seçili kaynağa göre tek bir müzik arayüzü sunar (mini oynatıcı, panel, sesli komut bunu kullanır).
final class MediaHub: ObservableObject {
    /// YouTube Music aramasında sonuca dokunmak gerekiyorsa Müzik paneli açılır
    static let showMusicPanel = Notification.Name("PoloPlay.showMusicPanel")

    @Published var source: MediaSource {
        didSet {
            UserDefaults.standard.set(source.rawValue, forKey: "media.source")
            if oldValue == .youtubeMusic && source != .youtubeMusic && yt.isPlaying { yt.pause() }
            if source == .youtubeMusic { yt.start() }
            AudioRouter.shared.ownPlaybackActive = source == .youtubeMusic
            updateActivity()
        }
    }
    /// Kontrolü olmayan kaynaklarda yerel tahmin
    @Published private(set) var localPlaying = false

    let apple: MusicController
    let spotify: SpotifyService
    /// Deneysel doğrudan kontrol + başka uygulama sesi algılama ("Diğer" kaynak için)
    let remote = MediaRemoteBridge.shared
    /// Uygulama içi YouTube Music
    let yt = YTMusicPlayer.shared

    var foreground = true { didSet { updateActivity() } }

    private var bag = Set<AnyCancellable>()

    init(apple: MusicController, spotify: SpotifyService) {
        self.apple = apple
        self.spotify = spotify
        source = MediaSource(rawValue: UserDefaults.standard.string(forKey: "media.source") ?? "") ?? .appleMusic
        apple.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        spotify.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        remote.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        yt.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        if source == .youtubeMusic {
            AudioRouter.shared.ownPlaybackActive = true
            yt.start()
        }
        // Uygulama içi YouTube Music çalmaya başlarsa kaynak YouTube Music olur
        yt.$isPlaying
            .removeDuplicates()
            .filter { $0 }
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.source != .youtubeMusic else { return }
                    self.source = .youtubeMusic
                }
            }
            .store(in: &bag)
        // Arkada başka bir uygulama (YouTube Music) çalmaya başlarsa ve Apple Music çalmıyorsa
        // kaynak kendiliğinden YouTube Music olur (yedek plan: şarkı adı gelmese de durum doğru görünür)
        remote.$otherAudioPlaying
            .removeDuplicates()
            .sink { [weak self] playing in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.source == .other {
                        self.localPlaying = playing
                    }
                    guard playing else { return }
                    // başka bir uygulama çalıyorsa (ör. YouTube Music uygulaması) kaynak "Diğer" olur
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                        guard let self, self.remote.otherAudioPlaying, !self.apple.isPlaying,
                              !self.yt.isPlaying, self.source == .appleMusic else { return }
                        self.source = .other
                        self.localPlaying = true
                    }
                }
            }
            .store(in: &bag)
        // Apple Music çalmaya başlarsa kaynak kendiliğinden Apple Music olur
        apple.$isPlaying
            .removeDuplicates()
            .filter { $0 }
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.source != .appleMusic, self.apple.hasTrack else { return }
                    self.source = .appleMusic
                }
            }
            .store(in: &bag)
        updateActivity()
    }

    private func updateActivity() {
        spotify.setActive(source == .spotify && foreground)
    }

    // MARK: Durum

    /// YouTube Music / diğer: MediaRemote deneyi tuttuysa şarkı bilgisi gösterilir
    private var remoteInfo: Bool { source == .other && remote.hasTrack }

    var hasNowPlaying: Bool { source == .appleMusic || source == .spotify || source == .youtubeMusic || remoteInfo }

    /// Doğrudan kontrol mü, Kısayollar mı (Müzik panelinde gösterilir)
    var controlModeText: String {
        if source == .youtubeMusic { return "PoloPlay içinde çalıyor · tam kontrol" }
        if remote.canControl { return "Doğrudan kontrol açık" }
        if remote.commandsBlocked { return "iOS doğrudan kontrolü engelledi · Kısayollar kullanılıyor" }
        return remote.otherAudioPlaying ? "Çalıyor · Kısayollarla kontrol" : "Kısayollarla kontrol"
    }

    var hasTrack: Bool {
        switch source {
        case .appleMusic: return apple.hasTrack
        case .spotify: return spotify.hasTrack
        case .youtubeMusic: return yt.hasTrack
        case .other: return remote.hasTrack
        }
    }

    var title: String {
        switch source {
        case .appleMusic: return apple.hasTrack ? apple.title : "Müzik çalmıyor"
        case .spotify: return spotify.hasTrack ? spotify.title : "Spotify"
        case .youtubeMusic: return yt.title ?? "YouTube Music"
        case .other: return remoteInfo ? (remote.title ?? "Medya") : "Medya"
        }
    }

    var subtitle: String {
        switch source {
        case .appleMusic:
            if apple.hasTrack { return apple.artist }
            return apple.isAuthorized ? "Bir şarkı seç" : "Müzik izni gerekli"
        case .spotify:
            if spotify.hasTrack { return spotify.artist }
            return spotify.isConnected ? "Spotify'da bir şey çal" : "Ayarlardan Spotify'ı bağla"
        case .youtubeMusic:
            if let a = yt.artist, yt.hasTrack { return a }
            return yt.started ? "Müzik sayfasından bir şarkı seç" : "Müzik sayfasında giriş yap"
        case .other:
            if remoteInfo, let a = remote.artist, !a.isEmpty { return a }
            return remote.otherAudioPlaying ? "Çalıyor" : "Kısayollarla kontrol"
        }
    }

    var artwork: UIImage? {
        switch source {
        case .appleMusic: return apple.artwork
        case .spotify: return spotify.artwork
        case .youtubeMusic: return yt.artwork
        default: return remoteInfo ? remote.artwork : nil
        }
    }

    var isPlaying: Bool {
        switch source {
        case .appleMusic: return apple.isPlaying
        case .spotify: return spotify.isPlaying
        case .youtubeMusic: return yt.isPlaying
        default: return remoteInfo ? remote.isPlaying : (localPlaying || remote.otherAudioPlaying)
        }
    }

    var position: TimeInterval {
        switch source {
        case .appleMusic: return apple.position
        case .spotify: return spotify.position
        case .youtubeMusic: return yt.position
        default: return remoteInfo ? remote.position : 0
        }
    }

    var duration: TimeInterval {
        switch source {
        case .appleMusic: return apple.duration
        case .spotify: return spotify.duration
        case .youtubeMusic: return yt.duration
        default: return remoteInfo ? remote.duration : 0
        }
    }

    var canSeek: Bool {
        switch source {
        case .appleMusic: return apple.hasTrack
        case .spotify: return spotify.hasTrack && !spotify.premiumRequired
        case .youtubeMusic: return yt.hasTrack && yt.duration > 0
        default: return false
        }
    }

    var shuffleOn: Bool {
        switch source {
        case .appleMusic: return apple.shuffleOn
        case .spotify: return spotify.shuffleOn
        default: return false
        }
    }

    // MARK: Kontroller

    func togglePlay() {
        switch source {
        case .appleMusic: apple.togglePlay()
        case .spotify: spotify.togglePlay()
        case .youtubeMusic: yt.togglePlay()
        default:
            remote.send(.togglePlayPause) { MediaKeys.send(.playPause) }
            localPlaying.toggle()
        }
    }

    func play() {
        switch source {
        case .appleMusic: apple.play()
        case .spotify: spotify.play()
        case .youtubeMusic: yt.play()
        default:
            if remote.canControl {
                remote.send(.play) { MediaKeys.send(.playPause) }
                localPlaying = true
            } else if !isPlaying {
                MediaKeys.send(.playPause)
                localPlaying = true
            }
        }
    }

    func pause() {
        switch source {
        case .appleMusic: apple.pause()
        case .spotify: spotify.pause()
        case .youtubeMusic: yt.pause()
        default:
            if remote.canControl {
                remote.send(.pause) { MediaKeys.send(.playPause) }
            } else if isPlaying {
                MediaKeys.send(.playPause)
            }
            localPlaying = false
        }
    }

    func next() {
        switch source {
        case .appleMusic: apple.next()
        case .spotify: spotify.next()
        case .youtubeMusic: yt.next()
        default: remote.send(.nextTrack) { MediaKeys.send(.next) }
        }
    }

    func previous() {
        switch source {
        case .appleMusic: apple.previous()
        case .spotify: spotify.previous()
        case .youtubeMusic: yt.previous()
        default: remote.send(.previousTrack) { MediaKeys.send(.previous) }
        }
    }

    func seek(to seconds: TimeInterval) {
        switch source {
        case .appleMusic: apple.seek(to: seconds)
        case .spotify: spotify.seek(to: seconds)
        case .youtubeMusic: yt.seek(to: seconds)
        default: break
        }
    }

    func toggleShuffle() {
        switch source {
        case .appleMusic: apple.toggleShuffle()
        case .spotify: spotify.setShuffle(!spotify.shuffleOn)
        default: break
        }
    }

    func openApp() {
        if let url = source.appURL { UIApplication.shared.open(url) }
    }

    /// Sesli komut: "X çal". done(çalınan ad / açıklama) — nil: bulunamadı
    func playSearch(_ term: String, done: @escaping (String?) -> Void) {
        switch source {
        case .appleMusic:
            done(apple.playBest(matching: term))
        case .spotify:
            guard spotify.isConnected else {
                openURL("spotify:search:\(term)")
                done("Spotify'da \(term) aranıyor")
                return
            }
            spotify.playBest(term) { [weak self] name in
                if name == nil { self?.openURL("spotify:search:\(term)") }
                done(name ?? "Spotify'da \(term) aranıyor")
            }
        case .youtubeMusic:
            yt.search(term) { played in
                if played {
                    done("YouTube Music: \(term)")
                } else {
                    NotificationCenter.default.post(name: MediaHub.showMusicPanel, object: nil)
                    done("YouTube Music'te \(term) arandı · sonuca dokun")
                }
            }
        case .other:
            done(nil)
        }
    }

    private func openURL(_ string: String) {
        let encoded = string.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? string
        if let url = URL(string: encoded) { UIApplication.shared.open(url) }
    }
}
