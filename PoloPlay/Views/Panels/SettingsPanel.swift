import SwiftUI

/// Ayarlar: görünüm, navigasyon, ses çıkışı/mikrofon, ekran
struct SettingsPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: NavigationEngine
    @EnvironmentObject var audio: AudioRouter
    @EnvironmentObject var media: MediaHub
    @EnvironmentObject var spotify: SpotifyService
    @AppStorage("theme") private var theme = "auto"
    @AppStorage("map.satellite") private var satellite = false
    @AppStorage("map.traffic") private var traffic = true
    @AppStorage("voiceGuidance") private var voiceGuidance = true
    @AppStorage("keepAwake") private var keepAwake = true

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                group("Görünüm") {
                    row(icon: "circle.lefthalf.filled", title: "Tema") {
                        Picker("", selection: $theme) {
                            Text("Otomatik").tag("auto")
                            Text("Koyu").tag("dark")
                            Text("Açık").tag("light")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 210)
                    }
                    divider
                    toggleRow(icon: "globe.europe.africa.fill", title: "Uydu görünümü", isOn: $satellite)
                    divider
                    toggleRow(icon: "car.2.fill", title: "Trafik yoğunluğu", isOn: $traffic)
                }

                group("Navigasyon") {
                    toggleRow(icon: "speaker.wave.2.fill", title: "Sesli yönlendirme", isOn: $voiceGuidance)
                    divider
                    placeRow(icon: "house.fill", title: "Ev", place: nav.home,
                             set: { model.openSearch(.setHome) }, clear: { nav.home = nil })
                    divider
                    placeRow(icon: "briefcase.fill", title: "İş", place: nav.work,
                             set: { model.openSearch(.setWork) }, clear: { nav.work = nil })
                }

                group("Müzik") {
                    row(icon: "music.note.list", title: "Kaynak") {
                        Picker("", selection: $media.source) {
                            ForEach(MediaSource.allCases) { s in
                                Text(s.title).tag(s)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(PP.accent)
                    }
                    divider
                    row(icon: "dot.radiowaves.left.and.right", title: "Spotify") {
                        if spotify.isConnected {
                            Text(spotify.premiumRequired ? "Bağlı (Premium yok)" : "Bağlı")
                                .font(.system(size: 13))
                                .foregroundStyle(PP.green)
                            Button("Çıkış") { spotify.disconnect() }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(PP.red)
                        } else {
                            Button("Bağla") {
                                media.source = .spotify
                                model.toggle(.music)
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PP.accent)
                        }
                    }
                }

                VStack(spacing: 6) {
                    SectionTitle(text: "YouTube Music ve diğer uygulamalar").padding(.leading, 4)
                    ShortcutSetupSteps()
                }

                group("Ses") {
                    row(icon: "cable.connector", title: "Çıkış") {
                        HStack(spacing: 6) {
                            if audio.isWiredOutput {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(PP.green)
                            }
                            Text(audio.outputName)
                                .font(.system(size: 13))
                                .foregroundStyle(PP.sub)
                                .lineLimit(1)
                        }
                    }
                    divider
                    row(icon: "mic.fill", title: "Mikrofon") {
                        Text("iPhone mikrofonu (sabit)")
                            .font(.system(size: 13))
                            .foregroundStyle(PP.sub)
                    }
                    divider
                    row(icon: "waveform", title: "Ses testi") {
                        Button("Çal") {
                            AudioRouter.shared.speak("PoloPlay ses testi. Sesi arabanın hoparlörlerinden duyuyorsanız bağlantı tamam.")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PP.accent)
                    }
                }

                group("Ekran ve izinler") {
                    toggleRow(icon: "sun.max.fill", title: "Ekran hep açık kalsın", isOn: $keepAwake)
                    divider
                    row(icon: "lock.shield.fill", title: "İzinler (konum, mikrofon, kişiler, müzik)") {
                        Button("Ayarları aç") { openAppSettings() }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PP.accent)
                    }
                }

                Text("PoloPlay \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") · VW Polo 2014")
                    .font(.system(size: 12))
                    .foregroundStyle(PP.sub)
                    .padding(.bottom, 6)
            }
            .padding(14)
        }
        .onAppear { audio.refreshRoute() }
    }

    // MARK: Parçalar

    private var divider: some View {
        Rectangle().fill(PP.line).frame(height: 0.5).padding(.leading, 44)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 6) {
            SectionTitle(text: title).padding(.leading, 4)
            VStack(spacing: 0) { content() }
                .ppCard(radius: 14, fill: PP.cardHi)
        }
    }

    private func row<Trailing: View>(icon: String, title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PP.text)
                .frame(width: 22)
            Text(title)
                .font(.system(size: 15))
                .foregroundStyle(PP.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 46)
    }

    private func toggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        row(icon: icon, title: title) {
            Toggle("", isOn: isOn).labelsHidden().tint(PP.accent)
        }
    }

    private func placeRow(icon: String, title: String, place: SavedPlace?,
                          set: @escaping () -> Void, clear: @escaping () -> Void) -> some View {
        row(icon: icon, title: title) {
            if let place {
                Text(place.name)
                    .font(.system(size: 13))
                    .foregroundStyle(PP.sub)
                    .lineLimit(1)
                Button { clear() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(PP.sub)
                }
            }
            Button(place == nil ? "Ekle" : "Değiştir") { set() }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(PP.accent)
        }
    }
}
