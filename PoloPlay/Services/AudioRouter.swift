import AVFoundation
import Combine

/// Ses oturumu yönetimi.
/// - Çıkış: iPhone'a takılı kablo (AUX) → arabanın hoparlörleri.
/// - Giriş: her zaman iPhone'un kendi mikrofonu (AUX kablosu 4 pinli olsa bile).
/// - Sesli yönlendirme ve asistan yanıtları müziği kısarak (duck) konuşur.
final class AudioRouter: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = AudioRouter()

    @Published private(set) var outputName = "—"
    @Published private(set) var inputName = "—"
    @Published private(set) var isWiredOutput = false
    @Published private(set) var isSpeaking = false

    private let synth = AVSpeechSynthesizer()
    private var completions: [ObjectIdentifier: () -> Void] = [:]
    private var isRecording = false
    /// true: kayıt sırasında diğer uygulamaların (Spotify, YouTube Music…) sesi kesilmez, kısılır.
    var duckOthersWhileRecording = false
    /// AUX / kablo çıkarıldığında çağrılır (otomatik park kaydı için)
    var onWiredDisconnected: (() -> Void)?
    /// Kaynak uygulama içi YouTube Music: oturum .playback olur ve kaynak değişene kadar öyle kalır
    /// (şarkı başlarken/dururken kategori değişmez; değişirse iOS sesi kesip şarkıyı durdurur).
    /// Konuşma/kayıt sonrası da oturum kapatılmaz ki müzik kesilmesin.
    var ownPlaybackActive = false {
        didSet {
            guard oldValue != ownPlaybackActive, !isRecording, !isSpeaking else { return }
            activateIdle()
        }
    }

    private override init() {
        super.init()
        synth.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged),
                                               name: AVAudioSession.routeChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(mediaReset),
                                               name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        refreshRoute()
    }

    // MARK: Boşta oturum (başka uygulamaların sesini kesmez; ses seviyesi takibi için aktif)

    func activateIdle() {
        let s = AVAudioSession.sharedInstance()
        let category: AVAudioSession.Category = ownPlaybackActive ? .playback : .ambient
        let options: AVAudioSession.CategoryOptions = ownPlaybackActive ? [] : [.mixWithOthers]
        // zaten aynı ayardaysa dokunma: gereksiz değişiklik çalan sesi kesebilir
        if s.category != category || s.mode != .default || s.categoryOptions != options {
            try? s.setCategory(category, mode: .default, options: options)
        }
        try? s.setActive(true)
        refreshRoute()
    }

    @objc private func mediaReset() {
        DispatchQueue.main.async { self.activateIdle() }
    }

    @objc private func routeChanged(_ note: Notification) {
        let info = note.userInfo
        let reasonRaw = info?[AVAudioSessionRouteChangeReasonKey] as? UInt
        let previous = info?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
        let wasWired = previous?.outputs.contains { [.headphones, .lineOut, .usbAudio].contains($0.portType) } ?? false
        let unplugged = reasonRaw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue && wasWired
        DispatchQueue.main.async {
            if unplugged { self.onWiredDisconnected?() }
            if self.isRecording { self.preferBuiltInMic() }
            self.refreshRoute()
        }
    }

    func refreshRoute() {
        let route = AVAudioSession.sharedInstance().currentRoute
        let outs = route.outputs
        outputName = outs.isEmpty ? "—" : outs.map { Self.portLabel($0) }.joined(separator: ", ")
        let ins = route.inputs
        inputName = ins.isEmpty ? "iPhone Mikrofonu" : ins.map { Self.portLabel($0) }.joined(separator: ", ")
        isWiredOutput = outs.contains { [.headphones, .lineOut, .usbAudio].contains($0.portType) }
    }

    private static func portLabel(_ port: AVAudioSessionPortDescription) -> String {
        switch port.portType {
        case .headphones: return "AUX / Kulaklık çıkışı"
        case .lineOut: return "Hat çıkışı (AUX)"
        case .usbAudio: return "USB ses (AUX adaptörü)"
        case .builtInSpeaker: return "iPhone hoparlörü"
        case .builtInReceiver: return "iPhone ahizesi"
        case .builtInMic: return "iPhone Mikrofonu"
        case .headsetMic: return "Kablo mikrofonu"
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE: return "Bluetooth: \(port.portName)"
        case .carAudio: return "CarPlay"
        default: return port.portName
        }
    }

    // MARK: Sesli komut kaydı

    func beginRecording() throws {
        stopSpeaking()
        let s = AVAudioSession.sharedInstance()
        var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP]
        if duckOthersWhileRecording { options.insert(.duckOthers) }
        try s.setCategory(.playAndRecord, mode: .measurement, options: options)
        try s.setActive(true)
        isRecording = true
        preferBuiltInMic()
    }

    func endRecording() {
        isRecording = false
        if !ownPlaybackActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        activateIdle()
    }

    /// Kablodaki (araba tarafında olmayan) mikrofon yerine iPhone'un alt mikrofonunu seçer.
    private func preferBuiltInMic() {
        let s = AVAudioSession.sharedInstance()
        guard let mic = s.availableInputs?.first(where: { $0.portType == .builtInMic }) else { return }
        if s.preferredInput?.uid != mic.uid {
            try? s.setPreferredInput(mic)
        }
        if let source = mic.dataSources?.first(where: { $0.orientation == .bottom }) ?? mic.dataSources?.first {
            try? mic.setPreferredDataSource(source)
        }
        refreshRoute()
    }

    // MARK: Konuşma (Türkçe)

    func speak(_ text: String, completion: (() -> Void)? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { completion?(); return }
        DispatchQueue.main.async {
            if !self.isRecording && !self.ownPlaybackActive {
                let s = AVAudioSession.sharedInstance()
                try? s.setCategory(.playback, mode: .voicePrompt,
                                   options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
                try? s.setActive(true)
            }
            let u = AVSpeechUtterance(string: trimmed)
            u.voice = AVSpeechSynthesisVoice(language: "tr-TR")
            u.rate = AVSpeechUtteranceDefaultSpeechRate
            u.volume = 1
            u.preUtteranceDelay = 0.05
            if let completion { self.completions[ObjectIdentifier(u)] = completion }
            self.isSpeaking = true
            self.synth.speak(u)
        }
    }

    func stopSpeaking() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        utteranceEnded(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        utteranceEnded(utterance)
    }

    private func utteranceEnded(_ utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            let done = self.completions.removeValue(forKey: ObjectIdentifier(utterance))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                if !self.synth.isSpeaking {
                    self.isSpeaking = false
                    if !self.isRecording {
                        // müziğin sesini geri aç
                        if !self.ownPlaybackActive {
                            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                        }
                        self.activateIdle()
                    }
                }
                done?()
            }
        }
    }
}
