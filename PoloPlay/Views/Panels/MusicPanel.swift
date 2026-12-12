import SwiftUI
import MediaPlayer

/// Müzik: kaynak seçimi (Apple Music / Spotify / YouTube Music / Diğer), çalan şarkı ve kitaplık
struct MusicPanel: View {
    @EnvironmentObject var media: MediaHub

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 10) {
                SourcePicker()
                NowPlayingView()
            }
            .frame(width: 206)
            .padding(.vertical, 10)
            .padding(.horizontal, 12)

            Rectangle().fill(PP.line).frame(width: 0.5)

            Group {
                switch media.source {
                case .appleMusic: AppleLibraryView()
                case .spotify: SpotifyLibraryView()
                case .youtubeMusic: YTMusicPane()
                case .other: BridgeInfoView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Uygulama içi YouTube Music sayfası: giriş, arama, listeler. Seçilen şarkı PoloPlay'de çalar.
struct YTMusicPane: View {
    @ObservedObject private var yt = YTMusicPlayer.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { yt.goBack() } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PP.text)
                        .frame(width: 44, height: 40)
                        .background(PP.cardHi, in: Capsule())
                }
                Button { yt.goHome() } label: {
                    Image(systemName: "house.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PP.text)
                        .frame(width: 44, height: 40)
                        .background(PP.cardHi, in: Capsule())
                }
                Text("YouTube Music")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PP.sub)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if yt.isLoading {
                    ProgressView().controlSize(.small)
                }
            }
            .buttonStyle(PressableStyle())
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            YTMusicWebContainer()
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding([.horizontal, .bottom], 8)
        }
    }
}

/// Kaynak simgeleri
struct SourcePicker: View {
    @EnvironmentObject var media: MediaHub

    var body: some View {
        HStack(spacing: 8) {
            ForEach(MediaSource.allCases) { s in
                Button {
                    media.source = s
                } label: {
                    Image(systemName: s.icon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 30)
                        .background(LinearGradient(colors: s.colors, startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .opacity(media.source == s ? 1 : 0.35)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(PP.text, lineWidth: media.source == s ? 1.5 : 0)
                        )
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(s.title)
            }
        }
    }
}

struct NowPlayingView: View {
    @EnvironmentObject var media: MediaHub
    @State private var scrubbing: Double?

    var body: some View {
        VStack(spacing: 8) {
            Artwork(image: media.artwork, size: 72, radius: 12, source: media.source)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 3)

            VStack(spacing: 2) {
                Text(media.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(PP.text)
                    .lineLimit(1)
                Text(media.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(PP.sub)
                    .lineLimit(1)
            }

            if media.hasNowPlaying {
                VStack(spacing: 2) {
                    Slider(value: Binding(
                        get: { scrubbing ?? media.position },
                        set: { scrubbing = $0 }
                    ), in: 0...max(media.duration, 1)) { editing in
                        if !editing, let s = scrubbing {
                            media.seek(to: s)
                            scrubbing = nil
                        }
                    }
                    .tint(PP.text)
                    .disabled(!media.canSeek)
                    HStack {
                        Text(Self.clock(scrubbing ?? media.position))
                        Spacer()
                        Text("-" + Self.clock(max(0, media.duration - (scrubbing ?? media.position))))
                    }
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(PP.sub)
                }
            } else {
                Button { media.openApp() } label: {
                    Label(openTitle, systemImage: "arrow.up.forward.app")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PP.accent)
                }
                .disabled(media.source.appURL == nil)
                .opacity(media.source.appURL == nil ? 0 : 1)
            }

            HStack(spacing: 0) {
                small(media.shuffleOn ? "shuffle.circle.fill" : "shuffle", active: media.shuffleOn,
                      enabled: media.source == .appleMusic || media.source == .spotify) { media.toggleShuffle() }
                Spacer(minLength: 0)
                big("backward.fill", 20) { media.previous() }
                Spacer(minLength: 0)
                big(playIcon, 26) { media.togglePlay() }
                Spacer(minLength: 0)
                big("forward.fill", 20) { media.next() }
                Spacer(minLength: 0)
                small(repeatIcon, active: repeatActive, enabled: media.source == .appleMusic) {
                    media.apple.cycleRepeat()
                }
            }
        }
    }

    private var openTitle: String { "\(media.source.title) aç" }

    private var playIcon: String {
        media.isPlaying ? "pause.fill" : "play.fill"
    }

    private var repeatActive: Bool {
        media.source == .appleMusic && media.apple.repeatMode != .none && media.apple.repeatMode != .default
    }

    private var repeatIcon: String {
        media.source == .appleMusic && media.apple.repeatMode == .one ? "repeat.1" : "repeat"
    }

    private func big(_ icon: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(PP.text)
                .frame(width: 36, height: 34)
        }
        .buttonStyle(PressableStyle())
    }

    private func small(_ icon: String, active: Bool, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? PP.accent : PP.sub)
                .frame(width: 28, height: 34)
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
    }

    static func clock(_ t: Double) -> String {
        guard t.isFinite else { return "0:00" }
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Apple Music kitaplığı

struct AppleLibraryView: View {
    @EnvironmentObject var music: MusicController
    @AppStorage("music.tab") private var tab = 0
    @State private var query = ""
    @State private var results: [MPMediaItem] = []

    var body: some View {
        if !music.isAuthorized {
            EmptyHint(icon: "music.note.list",
                      text: "Apple Music kitaplığına erişim izni gerekli.",
                      actionTitle: music.authorization == .notDetermined ? "İzin ver" : "Ayarları aç") {
                if music.authorization == .notDetermined { music.requestAccess() } else { openAppSettings() }
            }
        } else {
            VStack(spacing: 8) {
                Picker("", selection: $tab) {
                    Text("Listeler").tag(0)
                    Text("Yeni").tag(1)
                    Text("Ara").tag(2)
                }
                .pickerStyle(.segmented)

                if tab == 2 {
                    SearchField(text: $query, placeholder: "Şarkı, sanatçı, albüm")
                }

                if !music.libraryLoaded && tab != 2 {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) { rows }
                    }
                    .scrollDismissesKeyboard(.immediately)
                }
            }
            .padding(10)
            .onAppear { music.loadLibraryIfNeeded() }
            .onChange(of: query) { _, q in results = music.searchSongs(q) }
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch tab {
        case 0:
            if music.playlists.isEmpty { ListHint(text: "Kitaplığında çalma listesi yok.") }
            ForEach(music.playlists, id: \.persistentID) { list in
                MediaRow(image: list.representativeItem?.artwork?.image(at: CGSize(width: 80, height: 80)),
                         title: list.name ?? "Çalma listesi", subtitle: "\(list.count) şarkı",
                         icon: "music.note.list") {
                    music.play(playlist: list)
                }
            }
        case 1:
            if music.recentSongs.isEmpty { ListHint(text: "Kitaplığında şarkı yok.") }
            ForEach(music.recentSongs, id: \.persistentID) { item in
                songRow(item, queue: music.recentSongs)
            }
        default:
            if query.count >= 2 && results.isEmpty { ListHint(text: "Sonuç yok.") }
            ForEach(results, id: \.persistentID) { item in
                songRow(item, queue: results)
            }
        }
    }

    private func songRow(_ item: MPMediaItem, queue: [MPMediaItem]) -> some View {
        MediaRow(image: item.artwork?.image(at: CGSize(width: 80, height: 80)),
                 title: item.title ?? "Bilinmeyen", subtitle: item.artist ?? "", icon: "music.note") {
            music.play(items: queue, startAt: item)
        }
    }
}

// MARK: - Spotify

struct SpotifyLibraryView: View {
    @EnvironmentObject var spotify: SpotifyService
    @State private var tab = 0
    @State private var query = ""
    @State private var results: [SpotifyTrack] = []
    @State private var searchWork: DispatchWorkItem?

    var body: some View {
        if !spotify.isConnected {
            SpotifyConnectCard()
                .padding(12)
        } else {
            VStack(spacing: 8) {
                if spotify.premiumRequired {
                    Text("Premium olmayan hesap: kontroller Kısayollar üzerinden çalışır, listeler Spotify'da açılır.")
                        .font(.system(size: 11))
                        .foregroundStyle(PP.sub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Picker("", selection: $tab) {
                    Text("Listelerim").tag(0)
                    Text("Ara").tag(1)
                }
                .pickerStyle(.segmented)

                if tab == 1 {
                    SearchField(text: $query, placeholder: "Spotify'da ara")
                }

                ScrollView {
                    LazyVStack(spacing: 0) { rows }
                }
                .scrollDismissesKeyboard(.immediately)
            }
            .padding(10)
            .onAppear { if !spotify.playlistsLoaded { spotify.loadPlaylists() } }
            .onChange(of: query) { _, q in scheduleSearch(q) }
        }
    }

    @ViewBuilder
    private var rows: some View {
        if tab == 0 {
            if !spotify.playlistsLoaded {
                ProgressView().padding(.vertical, 24)
            } else if spotify.playlists.isEmpty {
                ListHint(text: "Çalma listesi bulunamadı.")
            }
            ForEach(spotify.playlists) { p in
                RemoteMediaRow(url: p.imageURL, title: p.name, subtitle: "\(p.total) şarkı", icon: "music.note.list") {
                    spotify.play(contextURI: p.uri)
                }
            }
        } else {
            if query.count >= 2 && results.isEmpty { ListHint(text: "Sonuç yok.") }
            ForEach(results) { t in
                RemoteMediaRow(url: t.imageURL, title: t.name, subtitle: t.artist, icon: "music.note") {
                    spotify.play(trackURIs: [t.uri])
                }
            }
        }
    }

    private func scheduleSearch(_ q: String) {
        searchWork?.cancel()
        let service = spotify
        let work = DispatchWorkItem {
            service.searchTracks(q) { tracks in
                if q == query { results = tracks }
            }
        }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
}

/// Spotify bağlantı kartı (Client ID + giriş)
struct SpotifyConnectCard: View {
    @EnvironmentObject var spotify: SpotifyService

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Label("Spotify'ı bağla", systemImage: "link")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(PP.text)
                Text("developer.spotify.com'da bir uygulama oluştur, Redirect URI olarak \(SpotifyService.redirectURI) ekle ve Web API'yi seç. Client ID'yi aşağıya yapıştır.")
                    .font(.system(size: 12))
                    .foregroundStyle(PP.sub)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Client ID", text: $spotify.clientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 14, design: .monospaced))
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(PP.cardHi)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Button {
                    spotify.connect()
                } label: {
                    HStack(spacing: 8) {
                        if spotify.isConnecting { ProgressView().tint(.white) }
                        Text(spotify.isConnecting ? "Bağlanıyor…" : "Spotify ile giriş yap")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(Color(light: 0x1DB954, dark: 0x1DB954))
                    .clipShape(Capsule())
                }
                .disabled(spotify.cleanClientID.isEmpty || spotify.isConnecting)
                .buttonStyle(PressableStyle())
                Text("Bağlamadan da kullanabilirsin: kontroller Kısayollar üzerinden çalışır (Ayarlar > Müzik).")
                    .font(.system(size: 11))
                    .foregroundStyle(PP.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - YouTube Music / diğer

struct BridgeInfoView: View {
    @EnvironmentObject var media: MediaHub

    private var searchNote: String {
        media.source == .youtubeMusic ? "YouTube Music'te arama açılır" : "çalan uygulama devam eder"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Label(media.source == .other ? "Diğer uygulamalar" : "\(media.source.title) kontrolü", systemImage: "command")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(PP.text)
                Text("iOS, başka uygulamaların çalan şarkısını paylaşmıyor. Oynat/duraklat ve ileri/geri, iOS Kısayollar üzerinden hangi uygulama çalıyorsa onu kontrol eder. Sesli komutta “… çal” dersen \(searchNote).")
                    .font(.system(size: 12))
                    .foregroundStyle(PP.sub)
                    .fixedSize(horizontal: false, vertical: true)
                Label(media.controlModeText,
                      systemImage: media.remote.canControl ? "checkmark.circle.fill" : "info.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(media.remote.canControl ? PP.green : PP.sub)
                    .fixedSize(horizontal: false, vertical: true)
                ShortcutSetupSteps()
            }
            .padding(12)
        }
    }
}

/// Kısayol kurulum adımları (bir kez yapılır)
struct ShortcutSetupSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Bir kerelik kurulum: Kısayollar uygulamasında 3 kısayol oluştur.")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PP.text)
            step("PP Oynat", "Oynat/Duraklat")
            step("PP Sonraki", "İleri Atla")
            step("PP Onceki", "Geri Atla")
            Text("Her kısayola yalnızca o tek eylemi ekle; adı tam olarak böyle olsun. Düğmeye bastığında Kısayollar bir an açılıp PoloPlay'e geri döner.")
                .font(.system(size: 11))
                .foregroundStyle(PP.sub)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
            } label: {
                Label("Kısayollar'ı aç", systemImage: "arrow.up.forward.app")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PP.accent)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ppCard(radius: 12, fill: PP.cardHi)
    }

    private func step(_ name: String, _ action: String) -> some View {
        HStack(spacing: 6) {
            Text(name)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(PP.text)
            Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(PP.sub)
            Text(action).font(.system(size: 12)).foregroundStyle(PP.sub)
        }
    }
}

// MARK: - Satırlar

struct ListHint: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(PP.sub)
            .padding(.vertical, 24)
    }
}

struct MediaRow: View {
    let image: UIImage?
    let title: String
    let subtitle: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        PP.cardHi
                        Image(systemName: icon).foregroundStyle(PP.sub)
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                RowText(title: title, subtitle: subtitle)
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct RemoteMediaRow: View {
    let url: URL?
    let title: String
    let subtitle: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ZStack {
                            PP.cardHi
                            Image(systemName: icon).foregroundStyle(PP.sub)
                        }
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                RowText(title: title, subtitle: subtitle)
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct RowText: View {
    let title: String
    let subtitle: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PP.text)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(PP.sub)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
