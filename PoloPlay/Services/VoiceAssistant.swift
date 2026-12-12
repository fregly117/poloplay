import Foundation
import Speech
import AVFoundation
import Combine

/// iPhone mikrofonuyla Türkçe konuşma tanıma. Komut ya da dikte modunda çalışır.
final class VoiceAssistant: ObservableObject {
    enum Phase { case idle, listening, speaking }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var transcript = ""
    @Published private(set) var reply = ""
    @Published private(set) var level: CGFloat = 0
    @Published private(set) var isPresented = false
    @Published private(set) var isDictation = false

    /// Tanımayı iyileştirmek için kişi adları vb.
    var contextualStrings: [String] = []

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "tr-TR"))
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silenceWork: DispatchWorkItem?
    private var hardStop: DispatchWorkItem?
    private var onFinal: ((String) -> Void)?
    private var finished = true
    private var session = 0

    // MARK: İzinler

    private func requestPermissions(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                DispatchQueue.main.async { done(false) }
                return
            }
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async { done(granted) }
            }
        }
    }

    // MARK: Dinleme

    func listen(dictation: Bool = false, onFinal: @escaping (String) -> Void) {
        if phase == .listening { finish(); return }
        requestPermissions { [weak self] granted in
            guard let self else { return }
            guard granted else {
                self.present("Mikrofon ve konuşma tanıma izni gerekli. iOS Ayarları > PoloPlay bölümünden izin verin.")
                return
            }
            self.begin(dictation: dictation, onFinal: onFinal)
        }
    }

    private func begin(dictation: Bool, onFinal: @escaping (String) -> Void) {
        guard let recognizer, recognizer.isAvailable else {
            present("Konuşma tanıma şu an kullanılamıyor. İnternet bağlantısını kontrol edin.")
            return
        }
        session += 1
        let current = session
        transcript = ""
        reply = ""
        isDictation = dictation
        finished = false
        self.onFinal = onFinal
        isPresented = true

        do {
            try AudioRouter.shared.beginRecording()
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw NSError(domain: "PoloPlay", code: 1)
            }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.taskHint = dictation ? .dictation : .search
            request.addsPunctuation = dictation
            request.contextualStrings = Array(contextualStrings.prefix(100))

            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                request.append(buffer)
                let lvl = Self.level(of: buffer)
                DispatchQueue.main.async { self?.level = lvl }
            }
            engine.prepare()
            try engine.start()
            self.engine = engine
            self.request = request

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let failed = error != nil
                DispatchQueue.main.async {
                    guard let self, self.session == current, !self.finished else { return }
                    if let text, !text.isEmpty {
                        self.transcript = text
                        self.scheduleSilence(after: dictation ? 2.0 : 1.3)
                    }
                    if isFinal || failed { self.finish() }
                }
            }
            phase = .listening
            scheduleSilence(after: 6)
            let stop = DispatchWorkItem { [weak self] in
                guard let self, self.session == current else { return }
                self.finish()
            }
            hardStop = stop
            DispatchQueue.main.asyncAfter(deadline: .now() + (dictation ? 30 : 12), execute: stop)
        } catch {
            teardown()
            present("Mikrofon başlatılamadı.")
        }
    }

    private func scheduleSilence(after seconds: Double) {
        silenceWork?.cancel()
        let current = session
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.session == current else { return }
            self.finish()
        }
        silenceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Dinlemeyi bitirir ve metni işler.
    func finish() {
        guard !finished else { return }
        finished = true
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let handler = onFinal
        onFinal = nil
        teardown()
        if text.isEmpty {
            present("Sizi duyamadım.", speak: false)
        } else {
            handler?(text)
        }
    }

    /// Her şeyi iptal eder ve paneli kapatır.
    func cancel() {
        finished = true
        onFinal = nil
        teardown()
        AudioRouter.shared.stopSpeaking()
        session += 1
        isPresented = false
        phase = .idle
    }

    private func teardown() {
        silenceWork?.cancel()
        hardStop?.cancel()
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        request?.endAudio()
        task?.cancel()
        engine = nil
        request = nil
        task = nil
        level = 0
        if phase == .listening { phase = .idle }
        AudioRouter.shared.endRecording()
    }

    /// Yanıtı gösterir, isterse seslendirir, sonra paneli kapatır.
    func present(_ text: String, speak: Bool = true, then: (() -> Void)? = nil) {
        reply = text
        isPresented = true
        phase = .speaking
        let current = session
        let close: () -> Void = { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                guard let self, self.session == current, self.phase == .speaking else { return }
                self.isPresented = false
                self.phase = .idle
            }
            then?()
        }
        if speak {
            AudioRouter.shared.speak(text, completion: close)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: close)
        }
    }

    private static func level(of buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let data = buffer.floatChannelData?[0] else { return 0 }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(n))
        let db = 20 * log10(max(rms, 0.000_01))
        return CGFloat(max(0, min(1, (db + 50) / 42)))
    }
}
