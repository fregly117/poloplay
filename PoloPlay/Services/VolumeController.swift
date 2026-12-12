import SwiftUI
import MediaPlayer
import AVFoundation
import Combine

/// iPhone sistem ses seviyesi (AUX çıkışının seviyesi) — okuma ve ayarlama.
final class VolumeController: ObservableObject {
    static let shared = VolumeController()

    @Published private(set) var volume: Float = AVAudioSession.sharedInstance().outputVolume

    private weak var volumeView: MPVolumeView?
    private var observation: NSKeyValueObservation?
    private var beforeMute: Float = 0.5

    private init() {
        observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] session, _ in
            let v = session.outputVolume
            DispatchQueue.main.async { self?.volume = v }
        }
    }

    func attach(_ view: MPVolumeView) {
        volumeView = view
    }

    private var slider: UISlider? {
        volumeView?.subviews.compactMap { $0 as? UISlider }.first
    }

    func set(_ value: Float) {
        let v = min(max(value, 0), 1)
        volume = v
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in
            self?.slider?.value = v
        }
    }

    func step(_ delta: Float) {
        set(volume + delta)
    }

    func toggleMute() {
        if volume > 0.001 {
            beforeMute = volume
            set(0)
        } else {
            set(beforeMute > 0.05 ? beforeMute : 0.5)
        }
    }

    var symbol: String {
        switch volume {
        case ..<0.01: return "speaker.slash.fill"
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }
}

/// Görünmez sistem ses görünümü: ses ayarını mümkün kılar ve iOS'un büyük ses balonunu gizler.
struct SystemVolumeHost: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        view.alpha = 0.011
        view.isUserInteractionEnabled = false
        VolumeController.shared.attach(view)
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}
