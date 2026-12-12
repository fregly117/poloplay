import SwiftUI

/// Alt çubuk: araç, uygulamalar, sesli komut, ses seviyesi (Tesla düzeni)
struct DockView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var voice: VoiceAssistant
    @EnvironmentObject var media: MediaHub

    var body: some View {
        HStack(spacing: 0) {
            Button { model.toggle(.car) } label: {
                Image(systemName: "car.side.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(model.panel == .car ? PP.accent : PP.text)
                    .frame(width: 52, height: 44)
            }
            .buttonStyle(PressableStyle())

            Spacer(minLength: 8)

            HStack(spacing: 14) {
                AppIconButton(icon: "phone.fill", colors: [Color(light: 0x5BE584, dark: 0x5BE584), PP.green],
                              active: model.panel == .phone) { model.toggle(.phone) }
                AppIconButton(icon: media.source.icon, colors: media.source.colors,
                              active: model.panel == .music) { model.toggle(.music) }
                MicButton(listening: voice.phase == .listening) { model.startVoice() }
                AppIconButton(icon: "message.fill", colors: [Color(light: 0x6EE7A0, dark: 0x6EE7A0), Color(light: 0x22B35E, dark: 0x22B35E)],
                              active: model.panel == .messages) { model.toggle(.messages) }
                AppIconButton(icon: "location.north.fill", colors: [Color(light: 0x7EA2FF, dark: 0x7EA2FF), PP.accent],
                              active: model.showSearch) { model.openSearch(.navigate) }
                AppIconButton(icon: "gearshape.fill", colors: [Color(light: 0xA1A4AB, dark: 0x8A8D94), Color(light: 0x6D7078, dark: 0x55585F)],
                              active: model.panel == .settings) { model.toggle(.settings) }
            }

            Spacer(minLength: 8)

            VolumeControl()
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PP.dock.ignoresSafeArea())
        .overlay(alignment: .top) {
            Rectangle().fill(PP.line).frame(height: 0.5)
        }
    }
}

struct AppIconButton: View {
    let icon: String
    let colors: [Color]
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Circle()
                    .fill(active ? PP.text : Color.clear)
                    .frame(width: 4, height: 4)
            }
            .padding(.top, 4)
        }
        .buttonStyle(PressableStyle())
    }
}

struct MicButton: View {
    let listening: Bool
    let action: () -> Void
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if listening {
                    Circle()
                        .fill(PP.accent.opacity(0.25))
                        .frame(width: 54, height: 54)
                        .scaleEffect(pulse ? 1.15 : 0.9)
                        .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulse)
                        .onAppear { pulse = true }
                        .onDisappear { pulse = false }
                }
                Image(systemName: "mic.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(listening ? .white : PP.text)
                    .frame(width: 44, height: 44)
                    .background(listening ? PP.accent : PP.cardHi)
                    .clipShape(Circle())
            }
            .frame(width: 54, height: 54)
        }
        .buttonStyle(PressableStyle())
    }
}

struct VolumeControl: View {
    @EnvironmentObject var volume: VolumeController

    var body: some View {
        HStack(spacing: 8) {
            Button { volume.step(-0.0625) } label: {
                Image(systemName: "minus")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(PP.text)
                    .frame(width: 48, height: 48)
                    .background(PP.cardHi)
                    .clipShape(Circle())
            }
            Button { volume.toggleMute() } label: {
                VStack(spacing: 4) {
                    Image(systemName: volume.symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(volume.volume < 0.01 ? PP.red : PP.text)
                        .frame(height: 22)
                    Capsule().fill(PP.line)
                        .frame(width: 32, height: 4)
                        .overlay(alignment: .leading) {
                            Capsule().fill(PP.text)
                                .frame(width: 32 * CGFloat(volume.volume), height: 4)
                        }
                }
                .frame(width: 46, height: 48)
                .contentShape(Rectangle())
            }
            Button { volume.step(0.0625) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(PP.text)
                    .frame(width: 48, height: 48)
                    .background(PP.cardHi)
                    .clipShape(Circle())
            }
        }
        .buttonStyle(PressableStyle())
    }
}
