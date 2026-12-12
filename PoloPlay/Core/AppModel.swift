import SwiftUI
import MessageUI
import MapKit
import Combine

enum Panel: String {
    case none, car, phone, music, messages, settings

    var title: String {
        switch self {
        case .none: return ""
        case .car: return "Polo"
        case .phone: return "Telefon"
        case .music: return "Müzik"
        case .messages: return "Mesajlar"
        case .settings: return "Ayarlar"
        }
    }
}

enum SearchPurpose { case navigate, setHome, setWork }

struct ComposerRequest: Identifiable {
    let id = UUID()
    let recipients: [String]
    let body: String
}

/// Uygulamanın merkezi: servisleri birbirine bağlar, panel durumunu ve sesli komutları yönetir.
final class AppModel: ObservableObject {
    @Published var panel: Panel = .none
    @Published var showSearch = false
    @Published var searchPurpose: SearchPurpose = .navigate
    @Published var composer: ComposerRequest?
    @Published var toast: String?

    let location = LocationService()
    let nav = NavigationEngine()
    let music: MusicController
    let spotify: SpotifyService
    let media: MediaHub
    let contacts = ContactsService()
    let voice = VoiceAssistant()
    let weather = WeatherService()
    let volume = VolumeController.shared
    let audio = AudioRouter.shared

    private var bag = Set<AnyCancellable>()
    private var booted = false
    private var toastWork: DispatchWorkItem?

    init() {
        let appleMusic = MusicController()
        let spotifyService = SpotifyService()
        music = appleMusic
        spotify = spotifyService
        media = MediaHub(apple: appleMusic, spotify: spotifyService)
        spotify.$lastError
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] text in self?.showToast(text) }
            .store(in: &bag)
        nav.speak = { text in
            let enabled = UserDefaults.standard.object(forKey: "voiceGuidance") as? Bool ?? true
            if enabled { AudioRouter.shared.speak(text) }
        }
        location.onLocation = { [weak self] loc in
            self?.nav.update(location: loc)
            self?.weather.update(for: loc)
        }
        audio.onWiredDisconnected = { [weak self] in
            self?.autoSaveParking()
        }
        nav.onMessage = { [weak self] text in
            self?.showToast(text)
        }
        NotificationCenter.default.publisher(for: MediaHub.showMusicPanel)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.showSearch = false
                self.panel = .music
            }
            .store(in: &bag)
        contacts.$contacts
            .sink { [weak self] list in
                self?.voice.contextualStrings = list.prefix(80).map(\.name)
            }
            .store(in: &bag)
    }

    func bootstrap() {
        guard !booted else { return }
        booted = true
        audio.activateIdle()
        location.start()
        music.requestAccess()
        contacts.loadIfAuthorized()   // izin, Telefon / Mesajlar ilk açıldığında istenir
    }

    func toggle(_ p: Panel) {
        showSearch = false
        panel = (panel == p) ? .none : p
    }

    func closePanel() { panel = .none }

    func openSearch(_ purpose: SearchPurpose = .navigate) {
        searchPurpose = purpose
        nav.query = ""
        panel = .none
        showSearch = true
    }

    func showToast(_ text: String) {
        toast = text
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }

    // MARK: Mesaj

    func compose(to number: String?, body: String) {
        let recipients = number.map { [$0] } ?? []
        if MFMessageComposeViewController.canSendText() {
            composer = ComposerRequest(recipients: recipients, body: body)
        } else {
            var comps = URLComponents()
            comps.scheme = "sms"
            comps.path = recipients.first ?? ""
            if !body.isEmpty { comps.queryItems = [URLQueryItem(name: "body", value: body)] }
            if let url = comps.url { UIApplication.shared.open(url) }
        }
    }

    // MARK: Park

    /// AUX çıkarıldığında, araç duruyorsa park yerini kaydeder
    private func autoSaveParking() {
        guard location.speedKmh < 5, location.saveParking() else { return }
        showToast("AUX çıkarıldı · park yeri kaydedildi")
    }

    /// Polo'ya basılı tutunca
    func saveParkingManually() {
        if location.saveParking() {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showToast("Park yeri kaydedildi")
        } else {
            showToast("Konum henüz alınamadı")
        }
    }

    // MARK: Yerler

    func navigate(to place: SavedPlace) {
        nav.navigate(to: place.mapItem)
    }

    func navigateToCar() {
        guard let park = location.parking else {
            showToast("Kayıtlı park yeri yok")
            return
        }
        nav.navigate(to: park.mapItem, transport: .walking)
    }

    // MARK: Sesli asistan

    private var musicWasPlaying = false

    /// Apple Music sesli komut sırasında duraklatılır; diğer uygulamaların sesi kısılır (duck).
    private func pauseForListening() {
        musicWasPlaying = (media.source == .appleMusic || media.source == .youtubeMusic) && media.isPlaying
        if musicWasPlaying { media.pause() }
        AudioRouter.shared.duckOthersWhileRecording = media.source == .spotify || media.source == .other
    }

    func startVoice() {
        if voice.phase == .listening { voice.finish(); return }
        pauseForListening()
        voice.listen { [weak self] text in
            self?.handleVoice(text)
        }
    }

    func cancelVoice() {
        voice.cancel()
        if musicWasPlaying { media.play() }
        musicWasPlaying = false
    }

    /// Dikte (mesaj metni için)
    func dictate(_ done: @escaping (String) -> Void) {
        pauseForListening()
        voice.listen(dictation: true) { [weak self] text in
            guard let self else { return }
            done(text)
            self.voice.present("“\(text)”", speak: false) { [weak self] in
                guard let self else { return }
                if self.musicWasPlaying { self.media.play() }
                self.musicWasPlaying = false
            }
        }
    }

    private func respond(_ text: String, speak: Bool = true, resumeMusic: Bool = true) {
        let resume = resumeMusic && musicWasPlaying
        musicWasPlaying = false
        voice.present(text, speak: speak) { [weak self] in
            if resume { self?.media.play() }
        }
    }

    private func handleVoice(_ raw: String) {
        let cmd = VoiceCommand.parse(raw)
        switch cmd {
        case .cancelNavigation:
            if nav.isNavigating {
                nav.end()
                respond("Navigasyon sonlandırıldı.")
            } else {
                respond("Aktif bir rota yok.")
            }

        case .volume(let delta):
            if let delta {
                volume.step(delta)
                respond(delta > 0 ? "Ses açıldı." : "Ses kısıldı.", speak: false)
            } else {
                volume.set(0)
                respond("Ses kapatıldı.", speak: false)
            }

        case .call(let words, let digits):
            if let digits {
                respond("\(digits) aranıyor.", resumeMusic: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                    self?.contacts.call(digits)
                }
            } else if let c = contacts.bestMatch(for: words), let phone = c.primaryPhone {
                respond("\(c.name) aranıyor.", resumeMusic: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                    self?.contacts.call(phone.number, name: c.name)
                }
            } else if !contacts.hasAccess {
                if contacts.status == .notDetermined {
                    contacts.requestAccess()
                    respond("Önce rehber iznini ver, sonra tekrar söyle.")
                } else {
                    respond("Rehber izni yok. Ayarlar'dan PoloPlay için Kişiler iznini açın.")
                }
            } else {
                let who = words.joined(separator: " ")
                respond(who.isEmpty ? "Kimi arayayım?" : "Rehberde \(who) bulunamadı.")
            }

        case .message(let words, let body):
            guard let c = contacts.bestMatch(for: words), let phone = c.primaryPhone else {
                let who = words.joined(separator: " ")
                respond(who.isEmpty ? "Kime mesaj göndereyim?" : "Rehberde \(who) bulunamadı.")
                return
            }
            respond(body.isEmpty ? "\(c.name) için mesaj açıldı." : "Mesaj hazır, göndermek için dokunun.")
            compose(to: phone.number, body: body)

        case .goHome:
            if let home = nav.home {
                respond("Eve rota oluşturuluyor.", speak: false)
                navigate(to: home)
            } else {
                respond("Ev adresi kayıtlı değil. Ayarlar'dan ekleyebilirsiniz.")
            }

        case .goWork:
            if let work = nav.work {
                respond("İşe rota oluşturuluyor.", speak: false)
                navigate(to: work)
            } else {
                respond("İş adresi kayıtlı değil. Ayarlar'dan ekleyebilirsiniz.")
            }

        case .goToCar:
            if location.parking != nil {
                respond("Arabanıza yürüyüş rotası oluşturuluyor.", speak: false)
                navigateToCar()
            } else {
                respond("Kayıtlı park yeri yok.")
            }

        case .navigate(let candidates):
            let label = candidates.first ?? ""
            respond("Aranıyor: \(label)", speak: false)
            nav.search(candidates: candidates) { [weak self] item in
                guard let self else { return }
                if let item {
                    self.nav.navigate(to: item)
                } else {
                    AudioRouter.shared.speak("\(label) bulunamadı.")
                    self.showToast("\(label) bulunamadı")
                }
            }

        case .tripStatus:
            if nav.isNavigating {
                respond("Varışa \(TR.spokenDuration(nav.remainingTime)), \(TR.distance(nav.remainingDistance, spoken: true)) kaldı. Tahmini varış saati \(TR.time(nav.arrivalDate)).")
            } else {
                respond("Aktif bir rota yok.")
            }

        case .playMusic(let term):
            musicWasPlaying = false
            if let term {
                if media.source == .appleMusic && !music.isAuthorized {
                    respond("Müzik kitaplığı izni yok. Ayarlar'dan izin verin.")
                } else if media.source == .other {
                    media.play()
                    respond("Diğer kaynakta arama yapılamıyor; çalan uygulama devam ettirildi.", speak: false, resumeMusic: false)
                } else {
                    respond("\(term) aranıyor…", speak: false, resumeMusic: false)
                    media.playSearch(term) { [weak self] found in
                        guard let self else { return }
                        if let found {
                            self.showToast(found)
                        } else {
                            AudioRouter.shared.speak("\(term) bulunamadı.")
                            self.showToast("\(term) bulunamadı")
                        }
                    }
                }
            } else {
                media.play()
                respond("Müzik devam ediyor.", speak: false, resumeMusic: false)
            }

        case .pauseMusic:
            musicWasPlaying = false
            media.pause()
            respond("Müzik durduruldu.", speak: false, resumeMusic: false)

        case .nextTrack:
            musicWasPlaying = false
            media.next()
            if media.source == .appleMusic { music.play() }
            respond("Sonraki şarkı.", speak: false, resumeMusic: false)

        case .previousTrack:
            musicWasPlaying = false
            media.previous()
            if media.source == .appleMusic { music.play() }
            respond("Önceki şarkı.", speak: false, resumeMusic: false)

        case .shuffle:
            musicWasPlaying = false
            if !media.shuffleOn { media.toggleShuffle() }
            media.play()
            respond("Karışık çalınıyor.", speak: false, resumeMusic: false)

        case .time:
            respond("Saat \(TR.time(Date())).")

        case .unknown:
            respond("Anlayamadım. Örneğin: Annemi ara, Kadıköy'e git ya da Tarkan çal.")
        }
    }
}
