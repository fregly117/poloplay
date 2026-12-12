import SwiftUI

/// Ana ekran: solda araç paneli, sağda harita, altta dock. Uygulamalar haritanın üzerine açılır.
struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var voice: VoiceAssistant
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("theme") private var theme = "auto"
    @AppStorage("keepAwake") private var keepAwake = true

    private let dockHeight: CGFloat = 60

    var body: some View {
        GeometryReader { geo in
            let leftWidth = min(max(geo.size.width * 0.33, 230), 310)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    CarPanel()
                        .frame(width: leftWidth)
                    ZStack(alignment: .bottom) {
                        MapPanel()
                        if model.panel != .none {
                            PanelContainer()
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                                .zIndex(2)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                DockView()
                    .frame(height: dockHeight)
            }
        }
        .ignoresSafeArea(.keyboard)
        .background(PP.bg.ignoresSafeArea())
        .overlay {
            if model.showSearch {
                SearchOverlay()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.showSearch)
        .overlay {
            if voice.isPresented {
                VoiceOverlay()
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .overlay {
            GeometryReader { g in
                if g.size.height > g.size.width {
                    RotateHint()
                }
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                ToastView(text: toast)
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .background(SystemVolumeHost().frame(width: 2, height: 2).allowsHitTesting(false))
        .background(YTParkingHost().frame(width: 2, height: 2).allowsHitTesting(false))
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: model.panel)
        .animation(.easeInOut(duration: 0.2), value: voice.isPresented)
        .animation(.easeInOut(duration: 0.25), value: model.toast)
        .sheet(item: $model.composer) { req in
            MessageComposeView(recipients: req.recipients, body: req.body) {
                model.composer = nil
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(theme == "dark" ? .dark : (theme == "light" ? .light : nil))
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            model.bootstrap()
            UIApplication.shared.isIdleTimerDisabled = keepAwake
        }
        .onChange(of: keepAwake) { _, value in
            UIApplication.shared.isIdleTimerDisabled = value
        }
        .onChange(of: scenePhase) { _, phase in
            model.media.foreground = phase == .active
            if phase == .active {
                UIApplication.shared.isIdleTimerDisabled = keepAwake
                model.music.refresh()
                model.spotify.refreshPlayer()
                model.audio.refreshRoute()
            }
        }
    }
}

/// Dikey tutulduğunda gösterilir
struct RotateHint: View {
    var body: some View {
        ZStack {
            PP.bg
            VStack(spacing: 16) {
                Image(systemName: "rotate.right")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(PP.accent)
                Text("Telefonu yatay çevir")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(PP.text)
                Text("PoloPlay araç tutucuda yatay kullanılır.")
                    .font(.system(size: 14))
                    .foregroundStyle(PP.sub)
            }
            .padding(30)
        }
        .ignoresSafeArea()
    }
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(PP.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(PP.card)
            .clipShape(Capsule())
            .floatingShadow()
    }
}

/// Haritanın üzerine açılan uygulama paneli
struct PanelContainer: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.panel.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(PP.text)
                Spacer()
                Button {
                    model.closePanel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(PP.sub)
                        .frame(width: 32, height: 32)
                        .background(PP.cardHi)
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 15).onEnded { v in
                if v.translation.height > 60 { model.closePanel() }
            })

            Rectangle().fill(PP.line).frame(height: 0.5)

            Group {
                switch model.panel {
                case .car: CarInfoPanel()
                case .phone: PhonePanel()
                case .music: MusicPanel()
                case .messages: MessagesPanel()
                case .settings: SettingsPanel()
                case .none: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(PP.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 18, x: 0, y: 6)
        .padding(8)
    }
}
