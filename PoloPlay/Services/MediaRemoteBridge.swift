import Foundation
import UIKit
import AVFoundation
import Combine

/// DENEYSEL: iOS'un gizli MediaRemote çerçevesi üzerinden, hangi uygulama çalıyorsa (YouTube Music vb.)
/// çalan şarkıyı okumayı ve oynat/duraklat, ileri/geri komutlarını doğrudan göndermeyi dener.
/// Çerçeve çalışma anında yüklenir (dlopen); iOS izin vermezse hiçbir şey olmaz ve uygulama
/// Kısayollar köprüsüne (MediaKeys) döner. Uygulamayı çökertmez.
final class MediaRemoteBridge: ObservableObject {
    static let shared = MediaRemoteBridge()

    enum Command: Int32 {
        case play = 0, pause = 1, togglePlayPause = 2, stop = 3, nextTrack = 4, previousTrack = 5
    }

    @Published private(set) var title: String?
    @Published private(set) var artist: String?
    @Published private(set) var artwork: UIImage?
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isPlaying = false
    /// MediaRemote'tan gerçekten şarkı bilgisi geldi mi (deney tuttu mu)
    @Published private(set) var infoAvailable = false
    /// Gönderilen komutun işe yaramadığı görüldüyse true (o zaman Kısayollar kullanılır)
    @Published private(set) var commandsBlocked = false
    /// Başka bir uygulama ses çalıyor mu (AVAudioSession; şarkı adını vermez, her zaman çalışır)
    @Published private(set) var otherAudioPlaying = false

    /// Çerçeve ve fonksiyonlar yüklendi mi
    private(set) var loaded = false

    private var elapsed: TimeInterval = 0
    private var elapsedAt = Date()
    private var rate: Double = 0
    private var artworkKey: Int?

    private typealias SendCommandFn = @convention(c) (Int32, CFDictionary?) -> Bool
    private typealias GetInfoFn = @convention(c) (DispatchQueue, @escaping @convention(block) (CFDictionary?) -> Void) -> Void
    private typealias GetIsPlayingFn = @convention(c) (DispatchQueue, @escaping @convention(block) (Bool) -> Void) -> Void
    private typealias RegisterFn = @convention(c) (DispatchQueue) -> Void

    private var sendCommand: SendCommandFn?
    private var getInfo: GetInfoFn?
    private var getIsPlaying: GetIsPlayingFn?
    private var timer: Timer?

    private init() {
        load()
        for name in ["kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                     "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                     "kMRMediaRemoteNowPlayingApplicationDidChangeNotification"] {
            NotificationCenter.default.addObserver(forName: Notification.Name(name), object: nil,
                                                   queue: .main) { [weak self] _ in
                self?.refresh()
            }
        }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
    }

    private func load() {
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        guard let handle = dlopen(path, RTLD_NOW) else { return }
        if let s = dlsym(handle, "MRMediaRemoteSendCommand") {
            sendCommand = unsafeBitCast(s, to: SendCommandFn.self)
        }
        if let s = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") {
            getInfo = unsafeBitCast(s, to: GetInfoFn.self)
        }
        if let s = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") {
            getIsPlaying = unsafeBitCast(s, to: GetIsPlayingFn.self)
        }
        if let s = dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications") {
            let register = unsafeBitCast(s, to: RegisterFn.self)
            register(DispatchQueue.main)
        }
        loaded = sendCommand != nil && getInfo != nil
    }

    /// Şu anki çalma konumu (saniye)
    var position: TimeInterval {
        guard duration > 0 else { return 0 }
        let p = elapsed + (isPlaying ? max(rate, 1) * Date().timeIntervalSince(elapsedAt) : 0)
        return min(max(p, 0), duration)
    }

    /// Çalan şarkı bilgisi okunabiliyor mu
    var hasTrack: Bool { infoAvailable && title != nil }

    /// Doğrudan kontrol kullanılabilir mi (bilgi geliyor ve komutların engellendiği görülmedi)
    var canControl: Bool { loaded && infoAvailable && !commandsBlocked }

    func refresh() {
        let other = AVAudioSession.sharedInstance().isOtherAudioPlaying
        if other != otherAudioPlaying { otherAudioPlaying = other }

        getInfo?(DispatchQueue.main) { [weak self] dict in
            self?.apply(dict)
        }
        getIsPlaying?(DispatchQueue.main) { [weak self] playing in
            guard let self, self.infoAvailable else { return }
            if self.isPlaying != playing { self.isPlaying = playing }
        }
    }

    private func apply(_ dict: CFDictionary?) {
        guard let dict, let info = (dict as NSDictionary) as? [String: Any],
              let t = info["kMRMediaRemoteNowPlayingInfoTitle"] as? String, !t.isEmpty else {
            if title != nil { title = nil; artist = nil; artwork = nil; duration = 0 }
            return
        }
        if !infoAvailable { infoAvailable = true }
        if title != t { title = t }
        let a = (info["kMRMediaRemoteNowPlayingInfoArtist"] as? String)
            ?? (info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String)
        if artist != a { artist = a }
        let d = (info["kMRMediaRemoteNowPlayingInfoDuration"] as? NSNumber)?.doubleValue ?? 0
        if duration != d { duration = d }
        elapsed = (info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? NSNumber)?.doubleValue ?? 0
        if let ts = info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date {
            elapsedAt = ts
        } else {
            elapsedAt = Date()
        }
        rate = (info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue ?? 0
        if let data = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data {
            let key = data.count ^ (data.prefix(64).hashValue)
            if key != artworkKey {
                artworkKey = key
                artwork = UIImage(data: data)
            }
        } else if artworkKey != nil {
            artworkKey = nil
            artwork = nil
        }
        objectWillChange.send()   // ilerleme çubuğu için
    }

    /// Komutu gönderir; 1,5 sn içinde hiçbir değişiklik olmazsa komutların engellendiğini varsayar
    /// ve yedeği (Kısayollar) çalıştırır.
    func send(_ command: Command, fallback: @escaping () -> Void) {
        guard canControl, let sendCommand else { fallback(); return }
        let beforeTitle = title
        let beforePlaying = isPlaying
        let beforeOther = otherAudioPlaying
        _ = sendCommand(command.rawValue, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                let changed: Bool
                switch command {
                case .nextTrack, .previousTrack:
                    // aynı şarkının başına dönme de olabilir: konum başa yakınsa sayılır
                    changed = self.title != beforeTitle || self.position < 4
                default:
                    changed = self.isPlaying != beforePlaying || self.otherAudioPlaying != beforeOther
                }
                if !changed {
                    self.commandsBlocked = true
                    fallback()
                }
            }
        }
    }
}
