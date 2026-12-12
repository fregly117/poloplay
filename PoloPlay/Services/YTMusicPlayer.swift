import Foundation
import UIKit
import SwiftUI
import WebKit
import Combine

/// YouTube Music, PoloPlay'in içinde (music.youtube.com) çalar. Böylece çalan uygulama PoloPlay olur:
/// şarkı adı, sanatçı, kapak, ilerleme ve oynat/duraklat/ileri/geri doğrudan kontrol edilir.
/// Giriş bir kez yapılır; çerezler saklanır.
final class YTMusicPlayer: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let shared = YTMusicPlayer()
    static let home = URL(string: "https://music.youtube.com/")!

    @Published private(set) var title: String?
    @Published private(set) var artist: String?
    @Published private(set) var artwork: UIImage?
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isLoading = false
    /// Web görünümü oluşturuldu mu
    @Published private(set) var started = false

    private var elapsed: TimeInterval = 0
    private var elapsedAt = Date()
    private var artworkURL: String?
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()

    private(set) var webView: WKWebView?
    /// Görünmez park yeri (RootView'da); panel kapalıyken web görünümü burada durur ve çalmaya devam eder
    weak var parkingView: UIView?
    private weak var visibleContainer: UIView?

    /// Google girişinin uygulama içi tarayıcıda engellenmemesi için standart iPhone Safari kimliği
    private static let userAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"

    /// Sayfa açılmadan çalışır: mediaSession komutlarını yakalar, durum ve kontrol fonksiyonları ekler
    private static let bridgeJS = """
    (function(){
      if (window.__pg) return;
      window.__pg = { handlers: {} };
      try {
        var ms = navigator.mediaSession;
        if (ms && ms.setActionHandler) {
          var orig = ms.setActionHandler.bind(ms);
          ms.setActionHandler = function(action, handler) {
            window.__pg.handlers[action] = handler;
            try { return orig(action, handler); } catch (e) {}
          };
        }
      } catch (e) {}
      window.__pg.media = function() {
        var list = document.querySelectorAll('video, audio');
        for (var i = 0; i < list.length; i++) { if (list[i].currentSrc || list[i].src) return list[i]; }
        return list.length ? list[0] : null;
      };
      window.__pg.state = function() {
        var m = window.__pg.media();
        var md = navigator.mediaSession ? navigator.mediaSession.metadata : null;
        var art = '';
        if (md && md.artwork && md.artwork.length) { art = md.artwork[md.artwork.length - 1].src || ''; }
        return JSON.stringify({
          title: md ? (md.title || '') : '',
          artist: md ? (md.artist || '') : '',
          art: art,
          paused: m ? m.paused : true,
          t: m ? (m.currentTime || 0) : 0,
          d: (m && isFinite(m.duration)) ? m.duration : 0
        });
      };
      window.__pg.cmd = function(c) {
        var m = window.__pg.media();
        var h = window.__pg.handlers;
        function click(sel) { var b = document.querySelector(sel); if (b) { b.click(); return true; } return false; }
        if (c === 'play' || (c === 'toggle' && m && m.paused)) {
          if (h.play) { h.play({ action: 'play' }); } else if (m) { m.play(); }
          return 'ok';
        }
        if (c === 'pause' || c === 'toggle') {
          if (h.pause) { h.pause({ action: 'pause' }); } else if (m) { m.pause(); }
          return 'ok';
        }
        if (c === 'next') {
          if (h.nexttrack) { h.nexttrack({ action: 'nexttrack' }); return 'ok'; }
          return click('.next-button, [aria-label="Next"], [aria-label="Sonraki"]') ? 'ok' : 'none';
        }
        if (c === 'prev') {
          if (h.previoustrack) { h.previoustrack({ action: 'previoustrack' }); return 'ok'; }
          return click('.previous-button, [aria-label="Previous"], [aria-label="Önceki"]') ? 'ok' : 'none';
        }
        return 'none';
      };
      window.__pg.seek = function(s) { var m = window.__pg.media(); if (m) m.currentTime = s; };
      window.__pg.vol = function(v) { var m = window.__pg.media(); if (m) m.volume = v; };
      window.__pg.playFirst = function() {
        var sels = [
          'ytmusic-card-shelf-renderer ytmusic-play-button-renderer',
          'ytmusic-shelf-renderer ytmusic-responsive-list-item-renderer ytmusic-play-button-renderer',
          'ytmusic-responsive-list-item-renderer ytmusic-item-thumbnail-overlay-renderer',
          'ytmusic-responsive-list-item-renderer a'
        ];
        for (var i = 0; i < sels.length; i++) {
          var b = document.querySelector(sels[i]);
          if (b) { b.click(); return 'ok'; }
        }
        return 'none';
      };
    })();
    """

    private override init() {
        super.init()
        // Navigasyon / asistan konuşurken müziği kıs
        AudioRouter.shared.$isSpeaking
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] speaking in
                self?.run("window.__pg && window.__pg.vol(\(speaking ? "0.25" : "1"))")
            }
            .store(in: &bag)
    }

    // MARK: Kurulum

    /// Web görünümünü oluşturur ve YouTube Music'i yükler (ilk kez kaynak seçildiğinde)
    func start() {
        guard webView == nil else { return }
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = false
        config.websiteDataStore = .default()
        let script = WKUserScript(source: Self.bridgeJS, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)

        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 600, height: 340), configuration: config)
        web.customUserAgent = Self.userAgent
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        webView = web
        started = true
        park()
        web.load(URLRequest(url: Self.home))

        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Paneldeki kapsayıcıda göster
    func show(in container: UIView) {
        start()
        guard let web = webView else { return }
        visibleContainer = container
        web.removeFromSuperview()
        web.frame = container.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(web)
    }

    /// Panel kapanınca görünmez park yerine taşı (çalmaya devam eder)
    func park(from container: UIView? = nil) {
        guard let web = webView else { return }
        if let container, visibleContainer !== container { return }
        visibleContainer = nil
        guard let parking = parkingView else { return }
        web.removeFromSuperview()
        web.autoresizingMask = []
        web.frame = CGRect(x: 0, y: 0, width: 600, height: 340)
        parking.addSubview(web)
    }

    func goBack() {
        if webView?.canGoBack == true { webView?.goBack() } else { goHome() }
    }

    func goHome() {
        start()
        webView?.load(URLRequest(url: Self.home))
    }

    // MARK: Durum

    var hasTrack: Bool { title != nil }

    var position: TimeInterval {
        guard duration > 0 else { return 0 }
        let p = elapsed + (isPlaying ? Date().timeIntervalSince(elapsedAt) : 0)
        return min(max(p, 0), duration)
    }

    private func poll() {
        guard let web = webView else { return }
        web.evaluateJavaScript("window.__pg ? window.__pg.state() : ''") { [weak self] result, _ in
            guard let self, let json = result as? String, let data = json.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            self.apply(obj)
        }
    }

    private func apply(_ obj: [String: Any]) {
        let t = (obj["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let a = (obj["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let paused = obj["paused"] as? Bool ?? true
        let d = (obj["d"] as? NSNumber)?.doubleValue ?? 0
        elapsed = (obj["t"] as? NSNumber)?.doubleValue ?? 0
        elapsedAt = Date()
        if title != t { title = t }
        if artist != a { artist = a }
        if duration != d { duration = d }
        let playing = !paused && t != nil
        if isPlaying != playing { isPlaying = playing }
        let art = obj["art"] as? String ?? ""
        if art != (artworkURL ?? "") {
            artworkURL = art
            loadArtwork(art)
        }
        objectWillChange.send()   // ilerleme çubuğu
    }

    private func loadArtwork(_ string: String) {
        guard let url = URL(string: string), !string.isEmpty else { artwork = nil; return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let image = data.flatMap { UIImage(data: $0) }
            DispatchQueue.main.async {
                guard let self, self.artworkURL == string else { return }
                self.artwork = image
            }
        }.resume()
    }

    // MARK: Kontroller

    private func run(_ js: String, done: ((String?) -> Void)? = nil) {
        guard let web = webView else { done?(nil); return }
        web.evaluateJavaScript(js) { result, _ in
            done?(result as? String)
        }
    }

    private func command(_ c: String) {
        start()
        run("window.__pg ? window.__pg.cmd('\(c)') : 'none'") { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.poll() }
        }
    }

    func togglePlay() { command("toggle") }
    func play() { command("play") }
    func pause() { command("pause") }
    func next() { command("next") }
    func previous() { command("prev") }

    func seek(to seconds: TimeInterval) {
        run("window.__pg && window.__pg.seek(\(max(0, seconds)))")
        elapsed = seconds
        elapsedAt = Date()
        objectWillChange.send()
    }

    /// Sesli komut: YouTube Music'te arar ve ilk sonucu çalmayı dener
    func search(_ term: String, done: @escaping (Bool) -> Void) {
        start()
        var comps = URLComponents(string: "https://music.youtube.com/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: term)]
        guard let url = comps?.url, let web = webView else { done(false); return }
        web.load(URLRequest(url: url))
        var attempts = 0
        func tryPlay() {
            attempts += 1
            run("window.__pg ? window.__pg.playFirst() : 'none'") { [weak self] result in
                if result == "ok" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        done(self?.isPlaying ?? false)
                    }
                } else if attempts < 6 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { tryPlay() }
                } else {
                    done(false)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { tryPlay() }
    }

    // MARK: WKNavigationDelegate / WKUIDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    /// Uygulama mağazası / YouTube Music uygulaması bağlantıları sayfada açılmasın
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        if scheme == "http" || scheme == "https" || scheme == "about" || scheme == "blob" || scheme == "data" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    /// Yeni pencere isteyen bağlantılar (Google girişi vb.) aynı görünümde açılır
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

/// RootView'da görünmez park yeri
struct YTParkingHost: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        view.clipsToBounds = true
        view.alpha = 0.011
        view.isUserInteractionEnabled = false
        YTMusicPlayer.shared.parkingView = view
        YTMusicPlayer.shared.park()
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Müzik panelinde YouTube Music sayfası (giriş, arama, listeler)
struct YTMusicWebContainer: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        container.clipsToBounds = true
        DispatchQueue.main.async {
            YTMusicPlayer.shared.show(in: container)
        }
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        YTMusicPlayer.shared.park(from: uiView)
    }
}
