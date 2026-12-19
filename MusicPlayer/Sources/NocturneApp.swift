import SwiftUI
import AVFoundation
import MediaPlayer
import UniformTypeIdentifiers

@main
struct NocturneApp: App {
    @StateObject private var player = MusicLibraryPlayer()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(player)
                .preferredColorScheme(.dark)
        }
    }
}

struct Track: Identifiable, Equatable {
    let id: UUID
    let title: String
    let artist: String
    let url: URL
    var duration: TimeInterval = 0

    init(url: URL) {
        self.id = UUID()
        self.url = url
        self.title = url.deletingPathExtension().lastPathComponent
        self.artist = "Yerel müzik"
    }
}

@MainActor
final class MusicLibraryPlayer: ObservableObject {
    @Published var tracks: [Track] = []
    @Published var currentTrack: Track?
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var selectedQuality = "320 kbps"
    @Published var isShuffle = false
    @Published var repeatEnabled = false
    private var audio: AVAudioPlayer?
    private var timer: Timer?

    init() {
        configureAudio()
        reloadLibrary()
        configureRemoteCommands()
    }

    private var musicFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OfflineMusic", isDirectory: true)
    }

    private func configureAudio() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { print("Audio session: \(error)") }
    }

    func reloadLibrary() {
        try? FileManager.default.createDirectory(at: musicFolder, withIntermediateDirectories: true)
        let urls = (try? FileManager.default.contentsOfDirectory(at: musicFolder, includingPropertiesForKeys: nil)) ?? []
        tracks = urls.filter { ["mp3", "m4a", "aac", "wav", "aiff", "caf"].contains($0.pathExtension.lowercased()) }
            .map(Track.init(url:))
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func importFiles(_ urls: [URL]) {
        for source in urls {
            let granted = source.startAccessingSecurityScopedResource()
            defer { if granted { source.stopAccessingSecurityScopedResource() } }
            let destination = musicFolder.appendingPathComponent(source.lastPathComponent)
            let unique = FileManager.default.fileExists(atPath: destination.path)
                ? musicFolder.appendingPathComponent("\(UUID().uuidString)-\(source.lastPathComponent)")
                : destination
            do { try FileManager.default.copyItem(at: source, to: unique) }
            catch { print("Import failed: \(error)") }
        }
        reloadLibrary()
    }

    func play(_ track: Track) {
        do {
            audio?.stop()
            audio = try AVAudioPlayer(contentsOf: track.url)
            audio?.prepareToPlay()
            audio?.play()
            currentTrack = track
            duration = audio?.duration ?? 0
            currentTime = 0
            isPlaying = true
            startTimer()
            updateNowPlaying()
        } catch { print("Playback failed: \(error)") }
    }

    func togglePlayback() {
        guard let audio else { return }
        if audio.isPlaying { audio.pause(); isPlaying = false }
        else { audio.play(); isPlaying = true }
        updateNowPlaying()
    }

    func seek(to value: Double) {
        audio?.currentTime = value
        currentTime = value
        updateNowPlaying()
    }

    func skip(_ seconds: Double) {
        seek(to: min(max(0, currentTime + seconds), duration))
    }

    func next() {
        guard !tracks.isEmpty else { return }
        guard let currentTrack, let index = tracks.firstIndex(of: currentTrack) else {
            play(tracks[0]); return
        }
        let nextIndex = isShuffle ? Int.random(in: tracks.indices) : (index + 1) % tracks.count
        play(tracks[nextIndex])
    }

    func previous() {
        guard !tracks.isEmpty else { return }
        if currentTime > 3 { seek(to: 0); return }
        let index = currentTrack.flatMap { tracks.firstIndex(of: $0) } ?? 0
        play(tracks[(index - 1 + tracks.count) % tracks.count])
    }

    func delete(_ track: Track) {
        if currentTrack == track { audio?.stop(); audio = nil; currentTrack = nil; isPlaying = false }
        try? FileManager.default.removeItem(at: track.url)
        reloadLibrary()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let audio = self.audio else { return }
                self.currentTime = audio.currentTime
                if !audio.isPlaying && self.isPlaying {
                    self.isPlaying = false
                    if self.repeatEnabled, let track = self.currentTrack { self.play(track) }
                    else if audio.currentTime >= audio.duration - 0.4 { self.next() }
                }
            }
        }
    }

    private func updateNowPlaying() {
        guard let track = currentTrack else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
    }

    private func configureRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }; return .success
        }
        commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayback() }; return .success
        }
        commands.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }; return .success
        }
        commands.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }; return .success
        }
        commands.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
    }
}

struct MainView: View {
    @EnvironmentObject private var player: MusicLibraryPlayer
    @State private var tab = 0
    @State private var showingImporter = false
    @State private var search = false
    @State private var query = ""
    @State private var showingQuality = false

    private let accent = Color(red: 0.77, green: 0.69, blue: 1.0)
    private var filteredTracks: [Track] {
        query.isEmpty ? player.tracks : player.tracks.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.09, blue: 0.16), Color(red: 0.035, green: 0.035, blue: 0.05), .black], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 26) {
                        if tab == 0 { homeContent }
                        else if tab == 1 { libraryContent }
                        else { downloadsContent }
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 18)
                    .padding(.bottom, 150)
                }
                Spacer(minLength: 0)
                bottomDock
            }
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { player.importFiles(urls) }
        }
        .confirmationDialog("İndirme kalitesi", isPresented: $showingQuality, titleVisibility: .visible) {
            ForEach(["128 kbps", "192 kbps", "256 kbps", "320 kbps"], id: \.self) { quality in
                Button(quality) { player.selectedQuality = quality }
            }
        } message: { Text("Bu tercih, desteklenen kaynaklardan alınacak yeni indirmeler için kalite hedefidir.") }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("NOCTURNE").font(.system(size: 12, weight: .black, design: .rounded)).tracking(3.2).foregroundStyle(accent)
                Text(tab == 0 ? "Ritmini yakala." : tab == 1 ? "Kütüphanen" : "Çevrimdışı").font(.system(size: 27, weight: .bold, design: .rounded))
            }
            Spacer()
            Button { showingImporter = true } label: {
                Image(systemName: "plus").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 46, height: 46).background(.white.opacity(0.09), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.08), lineWidth: 1))
            }
        }.padding(.horizontal, 22).padding(.top, 12)
    }

    private var homeContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 30).fill(LinearGradient(colors: [Color(red: 0.35, green: 0.25, blue: 0.55), Color(red: 0.12, green: 0.12, blue: 0.22), Color(red: 0.06, green: 0.06, blue: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().fill(accent.opacity(0.15)).frame(width: 190).blur(radius: 1).offset(x: 190, y: -55)
                VStack(alignment: .leading, spacing: 12) {
                    Text("YOUR SOUND. YOUR SPACE.").font(.system(size: 10, weight: .bold)).tracking(2.3).foregroundStyle(accent)
                    Text("Müziğin\nhep yanında.").font(.system(size: 34, weight: .bold, design: .rounded)).lineSpacing(-2)
                    Text("İndir. Sakla. İnternetsiz dinle.").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.68))
                    Button { showingImporter = true } label: {
                        HStack(spacing: 8) { Image(systemName: "arrow.down.to.line").font(.system(size: 12, weight: .bold)); Text("MÜZİK EKLE").font(.system(size: 11, weight: .heavy)).tracking(1.2) }
                            .foregroundStyle(.black).padding(.horizontal, 17).padding(.vertical, 12).background(accent, in: Capsule())
                    }.padding(.top, 4)
                }.padding(25)
            }.frame(height: 245).clipShape(RoundedRectangle(cornerRadius: 30))

            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("KÜTÜPHANEN").font(.system(size: 10, weight: .bold)).tracking(2).foregroundStyle(.white.opacity(0.45))
                    Text("Son eklenenler").font(.system(size: 21, weight: .bold, design: .rounded))
                }
                Spacer()
                Button("TÜMÜ") { tab = 1 }.font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(accent)
            }
            if player.tracks.isEmpty { emptyState }
            else { trackList(Array(player.tracks.prefix(4))) }
        }
    }

    private var libraryContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.4))
                TextField("Şarkı ara", text: $query).tint(accent)
            }.padding(15).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
            Text("\(player.tracks.count) PARÇA").font(.system(size: 10, weight: .bold)).tracking(2).foregroundStyle(.white.opacity(0.45))
            if filteredTracks.isEmpty { emptyState } else { trackList(filteredTracks) }
        }
    }

    private var downloadsContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("CİHAZINDA SAKLI").font(.system(size: 10, weight: .bold)).tracking(2).foregroundStyle(accent)
            Text("İnternet gerektirmez.").font(.system(size: 25, weight: .bold, design: .rounded))
            HStack(spacing: 13) {
                Image(systemName: "waveform.path").font(.system(size: 22)).foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Çevrimdışı arşiv").font(.system(size: 14, weight: .semibold))
                    Text("Dosyalar yalnızca bu iPhone'da tutulur.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Text("\(player.tracks.count)").font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(accent)
            }.padding(17).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 19))
            HStack {
                Text("İNDİRME KALİTESİ").font(.system(size: 10, weight: .bold)).tracking(1.8).foregroundStyle(.white.opacity(0.45))
                Spacer()
                Button { showingQuality = true } label: {
                    HStack(spacing: 7) { Text(player.selectedQuality); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(accent).padding(.horizontal, 12).padding(.vertical, 9).background(accent.opacity(0.12), in: Capsule())
                }
            }.padding(.top, 8)
            Text("Kalite seçimi, kaynağın sunduğu ve indirmeye izin verdiği ses sürümleri için tercih olarak saklanır.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
            trackList(player.tracks)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.note.list").font(.system(size: 28, weight: .light)).foregroundStyle(accent.opacity(0.8))
            Text("Henüz müzik eklenmedi").font(.system(size: 15, weight: .semibold))
            Text("iPhone'undaki ses dosyalarını ekleyerek çevrimdışı dinlemeye başla.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.45)).multilineTextAlignment(.center)
            Button("Dosyalardan seç") { showingImporter = true }.font(.system(size: 12, weight: .bold)).foregroundStyle(accent).padding(.top, 4)
        }.frame(maxWidth: .infinity).padding(.vertical, 38).padding(.horizontal, 22)
    }

    private func trackList(_ items: [Track]) -> some View {
        VStack(spacing: 5) {
            ForEach(items) { track in
                HStack(spacing: 13) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [accent.opacity(0.28), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: player.currentTrack == track && player.isPlaying ? "waveform" : "music.note").font(.system(size: 16, weight: .medium)).foregroundStyle(accent)
                    }.frame(width: 47, height: 47)
                    Button { player.play(track) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(track.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                            Text(track.artist).font(.system(size: 10)).foregroundStyle(.white.opacity(0.42))
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button { player.play(track) } label: {
                        Image(systemName: player.currentTrack == track && player.isPlaying ? "speaker.wave.2.fill" : "play.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(accent).frame(width: 34, height: 34)
                    }
                    Menu {
                        Button(role: .destructive) { player.delete(track) } label: { Label("Cihazdan sil", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(.white.opacity(0.4)).frame(width: 25, height: 34) }
                }.padding(.vertical, 7)
            }
        }
    }

    private var bottomDock: some View {
        VStack(spacing: 0) {
            if let track = player.currentTrack {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [accent.opacity(0.45), .black], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 40, height: 40).overlay(Image(systemName: "music.note").foregroundStyle(.white))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(track.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            Text("NOCTURNE • OFFLINE").font(.system(size: 8, weight: .bold)).tracking(1.2).foregroundStyle(accent)
                        }
                        Spacer()
                        Button { player.previous() } label: { Image(systemName: "backward.end.fill").font(.system(size: 14)) }
                        Button { player.togglePlayback() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 17)).frame(width: 39, height: 39).background(accent, in: Circle()).foregroundStyle(.black) }
                        Button { player.next() } label: { Image(systemName: "forward.end.fill").font(.system(size: 14)) }
                    }
                    Slider(value: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }), in: 0...max(player.duration, 1)).tint(accent)
                    HStack {
                        Text(time(player.currentTime)); Spacer(); Text(time(player.duration))
                    }.font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.35))
                }.padding(.horizontal, 20).padding(.top, 13).padding(.bottom, 10)
            }
            HStack(spacing: 0) {
                dockButton("house.fill", title: "Keşfet", index: 0)
                dockButton("music.note.list", title: "Kütüphane", index: 1)
                dockButton("arrow.down.circle", title: "Çevrimdışı", index: 2)
            }.padding(.top, 10).padding(.bottom, 8)
        }
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.5) }
    }

    private func dockButton(_ icon: String, title: String, index: Int) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.2)) { tab = index } } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium))
                Text(title).font(.system(size: 9, weight: .semibold))
            }.foregroundStyle(tab == index ? accent : .white.opacity(0.38)).frame(maxWidth: .infinity)
        }
    }

    private func time(_ value: TimeInterval) -> String {
        guard value.isFinite else { return "0:00" }
        return String(format: "%d:%02d", Int(value) / 60, Int(value) % 60)
    }
}
