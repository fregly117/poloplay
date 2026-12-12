import Foundation
import UIKit
import AuthenticationServices
import CryptoKit
import Combine

struct SpotifyPlaylist: Identifiable, Hashable {
    let id: String
    let name: String
    let uri: String
    let imageURL: URL?
    let total: Int
}

struct SpotifyTrack: Identifiable, Hashable {
    let id: String
    let name: String
    let artist: String
    let uri: String
    let imageURL: URL?
}

/// Spotify Web API: giriş (PKCE), çalan şarkı, kontrol, çalma listeleri, arama.
/// Okuma ücretsiz hesapta da çalışır; kontrol Premium ister — Premium yoksa Kısayol köprüsüne düşer.
final class SpotifyService: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let redirectURI = "poloplay://spotify-callback"
    private static let scopes = [
        "user-read-playback-state", "user-modify-playback-state", "user-read-currently-playing",
        "playlist-read-private", "playlist-read-collaborative", "user-library-read"
    ].joined(separator: " ")

    @Published var clientID: String {
        didSet { UserDefaults.standard.set(cleanClientID, forKey: "spotify.clientID") }
    }
    @Published private(set) var isConnected = false
    @Published private(set) var isConnecting = false
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var artwork: UIImage?
    @Published private(set) var isPlaying = false
    @Published private(set) var position: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var shuffleOn = false
    @Published private(set) var premiumRequired = false
    @Published private(set) var playlists: [SpotifyPlaylist] = []
    @Published private(set) var playlistsLoaded = false
    @Published var lastError: String?

    var hasTrack: Bool { !title.isEmpty }
    var cleanClientID: String { clientID.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var accessToken: String?
    private var refreshToken: String?
    private var expiry = Date.distantPast
    private var refreshWaiters: [(String?) -> Void] = []
    private var refreshing = false
    private var authSession: ASWebAuthenticationSession?
    private var timer: Timer?
    private var ticks = 0
    private var artworkURL: String?
    private var lastFetch = Date.distantPast

    override init() {
        let d = UserDefaults.standard
        clientID = d.string(forKey: "spotify.clientID") ?? ""
        super.init()
        accessToken = d.string(forKey: "spotify.access")
        refreshToken = d.string(forKey: "spotify.refresh")
        let exp = d.double(forKey: "spotify.expiry")
        expiry = exp > 0 ? Date(timeIntervalSince1970: exp) : .distantPast
        premiumRequired = d.bool(forKey: "spotify.premiumRequired")
        isConnected = refreshToken != nil
    }

    // MARK: Giriş

    func connect() {
        let cid = cleanClientID
        guard !cid.isEmpty else { lastError = "Önce Spotify Client ID gir."; return }
        let verifier = Self.randomVerifier()
        guard var comps = URLComponents(string: "https://accounts.spotify.com/authorize") else { return }
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: cid),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: Self.challenge(for: verifier)),
            URLQueryItem(name: "scope", value: Self.scopes)
        ]
        guard let url = comps.url else { return }
        isConnecting = true
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "poloplay") { [weak self] callback, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.authSession = nil
                let code = callback.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
                    .queryItems?.first(where: { $0.name == "code" })?.value
                guard let code else {
                    self.isConnecting = false
                    if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin { return }
                    self.lastError = "Spotify girişi tamamlanamadı. Client ID ve Redirect URI'yi kontrol et."
                    return
                }
                self.tokenRequest([
                    "grant_type": "authorization_code",
                    "code": code,
                    "redirect_uri": Self.redirectURI,
                    "client_id": cid,
                    "code_verifier": verifier
                ]) { ok in
                    self.isConnecting = false
                    if ok {
                        self.isConnected = true
                        self.lastError = nil
                        self.refreshPlayer()
                        self.loadPlaylists()
                    } else {
                        self.lastError = "Spotify bağlantısı kurulamadı."
                    }
                }
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        authSession = session
        if !session.start() {
            isConnecting = false
            lastError = "Spotify giriş ekranı açılamadı."
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        return windows.first(where: { $0.isKeyWindow }) ?? windows.first ?? ASPresentationAnchor()
    }

    func disconnect() {
        accessToken = nil
        refreshToken = nil
        expiry = .distantPast
        isConnected = false
        title = ""; artist = ""; artwork = nil; isPlaying = false; position = 0; duration = 0
        playlists = []
        playlistsLoaded = false
        saveTokens()
    }

    private func saveTokens() {
        let d = UserDefaults.standard
        d.set(accessToken, forKey: "spotify.access")
        d.set(refreshToken, forKey: "spotify.refresh")
        d.set(expiry.timeIntervalSince1970, forKey: "spotify.expiry")
    }

    private struct TokenResponse: Decodable {
        let access_token: String?
        let refresh_token: String?
        let expires_in: Double?
        let error: String?
    }

    private func tokenRequest(_ params: [String: String], done: @escaping (Bool) -> Void) {
        guard let url = URL(string: "https://accounts.spotify.com/api/token") else { done(false); return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.form(params).data(using: .utf8)
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            let token = data.flatMap { try? JSONDecoder().decode(TokenResponse.self, from: $0) }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let token, let access = token.access_token else {
                    if token?.error == "invalid_grant" { self.disconnect() }
                    done(false)
                    return
                }
                self.accessToken = access
                if let r = token.refresh_token { self.refreshToken = r }
                self.expiry = Date().addingTimeInterval(token.expires_in ?? 3600)
                self.saveTokens()
                done(true)
            }
        }.resume()
    }

    private func ensureToken(_ done: @escaping (String?) -> Void) {
        if let t = accessToken, expiry > Date().addingTimeInterval(60) { done(t); return }
        guard let refresh = refreshToken else { done(nil); return }
        refreshWaiters.append(done)
        guard !refreshing else { return }
        refreshing = true
        tokenRequest(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": cleanClientID]) { [weak self] ok in
            guard let self else { return }
            self.refreshing = false
            let waiters = self.refreshWaiters
            self.refreshWaiters = []
            let token = ok ? self.accessToken : nil
            waiters.forEach { $0(token) }
        }
    }

    // MARK: API

    private func api(_ method: String, _ path: String, query: [URLQueryItem] = [], json: [String: Any]? = nil,
                     done: @escaping (Data?, Int) -> Void) {
        ensureToken { token in
            guard let token, var comps = URLComponents(string: "https://api.spotify.com/v1" + path) else {
                done(nil, 401)
                return
            }
            if !query.isEmpty { comps.queryItems = query }
            guard let url = comps.url else { done(nil, 0); return }
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let json, let body = try? JSONSerialization.data(withJSONObject: json) {
                req.httpBody = body
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            } else if method != "GET" {
                req.httpBody = Data()
            }
            URLSession.shared.dataTask(with: req) { data, response, _ in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                DispatchQueue.main.async { done(data, code) }
            }.resume()
        }
    }

    // MARK: Çalan şarkı

    /// Kaynak Spotify iken ve uygulama öndeyken çağrılır.
    func setActive(_ active: Bool) {
        timer?.invalidate()
        timer = nil
        guard active, isConnected else { return }
        refreshPlayer()
        if !playlistsLoaded { loadPlaylists() }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.isPlaying && self.duration > 0 { self.position = min(self.position + 1, self.duration) }
            self.ticks += 1
            if self.ticks % 3 == 0 { self.refreshPlayer() }
        }
    }

    private struct PlayerState: Decodable {
        struct Image: Decodable { let url: String? }
        struct Named: Decodable { let name: String? }
        struct Album: Decodable { let images: [Image]? }
        struct Show: Decodable { let name: String?; let images: [Image]? }
        struct Item: Decodable {
            let name: String?
            let duration_ms: Double?
            let artists: [Named]?
            let album: Album?
            let show: Show?
            let images: [Image]?
        }
        let is_playing: Bool?
        let progress_ms: Double?
        let shuffle_state: Bool?
        let item: Item?
    }

    func refreshPlayer() {
        guard isConnected, Date().timeIntervalSince(lastFetch) > 0.8 else { return }
        lastFetch = Date()
        api("GET", "/me/player", query: [URLQueryItem(name: "additional_types", value: "episode")]) { [weak self] data, code in
            guard let self else { return }
            if code == 204 { self.isPlaying = false; return }
            guard code == 200, let data, let state = try? JSONDecoder().decode(PlayerState.self, from: data) else { return }
            self.isPlaying = state.is_playing ?? false
            self.shuffleOn = state.shuffle_state ?? false
            self.position = (state.progress_ms ?? 0) / 1000
            guard let item = state.item else { return }
            self.title = item.name ?? ""
            let artists = (item.artists ?? []).compactMap(\.name).joined(separator: ", ")
            self.artist = artists.isEmpty ? (item.show?.name ?? "") : artists
            self.duration = (item.duration_ms ?? 0) / 1000
            let images = item.album?.images ?? item.images ?? item.show?.images ?? []
            self.loadArtwork(images.first?.url)
        }
    }

    private func loadArtwork(_ urlString: String?) {
        guard urlString != artworkURL else { return }
        artworkURL = urlString
        guard let urlString, let url = URL(string: urlString) else { artwork = nil; return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let image = data.flatMap { UIImage(data: $0) }
            DispatchQueue.main.async {
                guard let self, self.artworkURL == urlString else { return }
                self.artwork = image
            }
        }.resume()
    }

    // MARK: Kontroller

    private func command(_ method: String, _ path: String, query: [URLQueryItem] = [], json: [String: Any]? = nil,
                         fallback: MediaKeys.Key?, onPremiumMissing: (() -> Void)? = nil) {
        if premiumRequired, let fallback {
            MediaKeys.send(fallback)
            return
        }
        api(method, path, query: query, json: json) { [weak self] _, code in
            guard let self else { return }
            switch code {
            case 200...299:
                self.setPremiumRequired(false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                    self.lastFetch = .distantPast
                    self.refreshPlayer()
                }
            case 403:
                self.setPremiumRequired(true)
                if let fallback { MediaKeys.send(fallback) }
                onPremiumMissing?()
            case 404:
                self.lastError = "Spotify'da açık bir cihaz yok. Spotify açılıyor…"
                if let url = URL(string: "spotify://") { UIApplication.shared.open(url) }
            default:
                if let fallback { MediaKeys.send(fallback) }
            }
        }
    }

    private func setPremiumRequired(_ value: Bool) {
        premiumRequired = value
        UserDefaults.standard.set(value, forKey: "spotify.premiumRequired")
    }

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        command("PUT", "/me/player/play", fallback: .playPause)
        isPlaying = true
    }

    func pause() {
        command("PUT", "/me/player/pause", fallback: .playPause)
        isPlaying = false
    }

    func next() { command("POST", "/me/player/next", fallback: .next) }
    func previous() { command("POST", "/me/player/previous", fallback: .previous) }

    func seek(to seconds: TimeInterval) {
        position = seconds
        command("PUT", "/me/player/seek",
                query: [URLQueryItem(name: "position_ms", value: String(Int(seconds * 1000)))], fallback: nil)
    }

    func setShuffle(_ on: Bool) {
        shuffleOn = on
        command("PUT", "/me/player/shuffle", query: [URLQueryItem(name: "state", value: on ? "true" : "false")],
                fallback: nil)
    }

    /// Çalma listesi / sanatçı / albüm çalar. Premium yoksa Spotify uygulamasında açar.
    func play(contextURI: String) {
        let open = { if let url = URL(string: contextURI) { UIApplication.shared.open(url) } }
        if premiumRequired { open(); return }
        command("PUT", "/me/player/play", json: ["context_uri": contextURI], fallback: nil, onPremiumMissing: open)
    }

    func play(trackURIs: [String]) {
        guard let first = trackURIs.first else { return }
        let open = { if let url = URL(string: first) { UIApplication.shared.open(url) } }
        if premiumRequired { open(); return }
        command("PUT", "/me/player/play", json: ["uris": trackURIs], fallback: nil, onPremiumMissing: open)
    }

    // MARK: Kitaplık

    private struct PlaylistPage: Decodable {
        struct Item: Decodable {
            struct Image: Decodable { let url: String? }
            struct Tracks: Decodable { let total: Int? }
            let id: String?
            let name: String?
            let uri: String?
            let images: [Image]?
            let tracks: Tracks?
        }
        let items: [Item?]?
    }

    func loadPlaylists() {
        api("GET", "/me/playlists", query: [URLQueryItem(name: "limit", value: "50")]) { [weak self] data, code in
            guard let self, code == 200, let data,
                  let page = try? JSONDecoder().decode(PlaylistPage.self, from: data) else { return }
            self.playlists = (page.items ?? []).compactMap { $0 }.compactMap { item in
                guard let id = item.id, let uri = item.uri else { return nil }
                return SpotifyPlaylist(id: id, name: item.name ?? "Çalma listesi", uri: uri,
                                       imageURL: item.images?.first?.url.flatMap { URL(string: $0) },
                                       total: item.tracks?.total ?? 0)
            }
            self.playlistsLoaded = true
        }
    }

    private struct SearchResponse: Decodable {
        struct Image: Decodable { let url: String? }
        struct Named: Decodable { let name: String? }
        struct Track: Decodable {
            struct Album: Decodable { let images: [Image]? }
            let id: String?
            let name: String?
            let uri: String?
            let artists: [Named]?
            let album: Album?
        }
        struct Artist: Decodable { let name: String?; let uri: String? }
        struct Playlist: Decodable { let name: String?; let uri: String? }
        struct Page<T: Decodable>: Decodable { let items: [T?]? }
        let tracks: Page<Track>?
        let artists: Page<Artist>?
        let playlists: Page<Playlist>?
    }

    func searchTracks(_ term: String, done: @escaping ([SpotifyTrack]) -> Void) {
        let q = term.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { done([]); return }
        api("GET", "/search", query: [URLQueryItem(name: "q", value: q), URLQueryItem(name: "type", value: "track"),
                                      URLQueryItem(name: "limit", value: "30")]) { data, code in
            guard code == 200, let data, let r = try? JSONDecoder().decode(SearchResponse.self, from: data) else {
                done([]); return
            }
            let tracks: [SpotifyTrack] = (r.tracks?.items ?? []).compactMap { $0 }.compactMap { t in
                guard let id = t.id, let uri = t.uri else { return nil }
                return SpotifyTrack(id: id, name: t.name ?? "", artist: (t.artists ?? []).compactMap(\.name).joined(separator: ", "),
                                    uri: uri, imageURL: t.album?.images?.last?.url.flatMap { URL(string: $0) })
            }
            done(tracks)
        }
    }

    /// Sesli komut: önce sanatçı, sonra çalma listesi, sonra şarkı.
    func playBest(_ term: String, done: @escaping (String?) -> Void) {
        api("GET", "/search", query: [URLQueryItem(name: "q", value: term),
                                      URLQueryItem(name: "type", value: "artist,playlist,track"),
                                      URLQueryItem(name: "limit", value: "5")]) { [weak self] data, code in
            guard let self else { return }
            guard code == 200, let data, let r = try? JSONDecoder().decode(SearchResponse.self, from: data) else {
                done(nil); return
            }
            let folded = TR.fold(term)
            let artists = (r.artists?.items ?? []).compactMap { $0 }
            let playlists = (r.playlists?.items ?? []).compactMap { $0 }
            let tracks = (r.tracks?.items ?? []).compactMap { $0 }
            if let a = artists.first(where: { TR.fold($0.name ?? "") == folded }), let uri = a.uri {
                self.play(contextURI: uri); done(a.name)
            } else if let p = playlists.first(where: { TR.fold($0.name ?? "").contains(folded) }), let uri = p.uri {
                self.play(contextURI: uri); done(p.name)
            } else if let t = tracks.first, let uri = t.uri {
                self.play(trackURIs: [uri]); done(t.name)
            } else if let a = artists.first, let uri = a.uri {
                self.play(contextURI: uri); done(a.name)
            } else {
                done(nil)
            }
        }
    }

    // MARK: PKCE yardımcıları

    private static func randomVerifier() -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<64).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }

    private static func challenge(for verifier: String) -> String {
        let hash = SHA256.hash(data: Data(verifier.utf8))
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func form(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
    }
}
