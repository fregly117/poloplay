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
    @Published var source: MediaSource {
        didSet {
            UserDefaults.standard.set(source.rawValue, forKey: "media.source")
            updateActivity()
        }
    }
    /// Kontrolü olmayan kaynaklarda yerel tahmin
    @Published private(set) var localPlaying = false

    let apple: MusicController
    let spotify: SpotifyService

    var foreground = true { didSet { updateActivity() } }

    private var bag = Set<AnyCancellable>()

    init(apple: MusicController, spotify: SpotifyService) {
        self.apple = apple
        self.spotify = spotify
        source = MediaSource(rawValue: UserDefaults.standard.string(forKey: "media.source") ?? "") ?? .appleMusic
        apple.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        spotify.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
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

    var hasNowPlaying: Bool { source == .appleMusic || source == .spotify }

    var hasTrack: Bool {
        switch source {
        case .appleMusic: return apple.hasTrack
        case .spotify: return spotify.hasTrack
        default: return false
        }
    }

    var title: String {
        switch source {
        case .appleMusic: return apple.hasTrack ? apple.title : "Müzik çalmıyor"
        case .spotify: return spotify.hasTrack ? spotify.title : "Spotify"
        case .youtubeMusic: return "YouTube Music"
        case .other: return "Medya"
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
        case .youtubeMusic, .other:
            return "Kısayollarla kontrol"
        }
    }

    var artwork: UIImage? {
        switch source {
        case .appleMusic: return apple.artwork
        case .spotify: return spotify.artwork
        default: return nil
        }
    }

    var isPlaying: Bool {
        switch source {
        case .appleMusic: return apple.isPlaying
        case .spotify: return spotify.isPlaying
        default: return localPlaying
        }
    }

    var position: TimeInterval {
        switch source {
        case .appleMusic: return apple.position
        case .spotify: return spotify.position
        default: return 0
        }
    }

    var duration: TimeInterval {
        switch source {
        case .appleMusic: return apple.duration
        case .spotify: return spotify.duration
        default: return 0
        }
    }

    var canSeek: Bool {
        switch source {
        case .appleMusic: return apple.hasTrack
        case .spotify: return spotify.hasTrack && !spotify.premiumRequired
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
        default:
            MediaKeys.send(.playPause)
            localPlaying.toggle()
        }
    }

    func play() {
        switch source {
        case .appleMusic: apple.play()
        case .spotify: spotify.play()
        default:
            if !localPlaying { MediaKeys.send(.playPause); localPlaying = true }
        }
    }

    func pause() {
        switch source {
        case .appleMusic: apple.pause()
        case .spotify: spotify.pause()
        default:
            MediaKeys.send(.playPause)
            localPlaying = false
        }
    }

    func next() {
        switch source {
        case .appleMusic: apple.next()
        case .spotify: spotify.next()
        default: MediaKeys.send(.next)
        }
    }

    func previous() {
        switch source {
        case .appleMusic: apple.previous()
        case .spotify: spotify.previous()
        default: MediaKeys.send(.previous)
        }
    }

    func seek(to seconds: TimeInterval) {
        switch source {
        case .appleMusic: apple.seek(to: seconds)
        case .spotify: spotify.seek(to: seconds)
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
            var comps = URLComponents(string: "https://music.youtube.com/search")
            comps?.queryItems = [URLQueryItem(name: "q", value: term)]
            if let url = comps?.url { UIApplication.shared.open(url) }
            done("YouTube Music'te \(term) aranıyor")
        case .other:
            done(nil)
        }
    }

    private func openURL(_ string: String) {
        let encoded = string.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? string
        if let url = URL(string: encoded) { UIApplication.shared.open(url) }
    }
}
