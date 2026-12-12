import SwiftUI
import UIKit

// MARK: - Renkler (Tesla arayüzüne yakın; koyu / açık tema otomatik)

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

enum PP {
    static let bg      = Color(light: 0xEDEEF0, dark: 0x000000)
    static let panel   = Color(light: 0xE3E4E7, dark: 0x0D0E10)
    static let card    = Color(light: 0xFFFFFF, dark: 0x1A1B1E)
    static let cardHi  = Color(light: 0xF1F2F4, dark: 0x25262A)
    static let dock    = Color(light: 0xF6F6F7, dark: 0x101113)
    static let text    = Color(light: 0x111214, dark: 0xF4F4F6)
    static let sub     = Color(light: 0x6A6D74, dark: 0x8C8F96)
    static let line    = Color(light: 0xD2D4D9, dark: 0x2A2B30)
    static let road    = Color(light: 0xCDCFD4, dark: 0x17181B)
    static let roadLine = Color(light: 0xFFFFFF, dark: 0x5A5D64)

    static let accent  = Color(uiColor: UIColor(hex: 0x3E6AE1))   // Tesla mavisi
    static let red     = Color(uiColor: UIColor(hex: 0xE82127))
    static let green   = Color(uiColor: UIColor(hex: 0x30C26E))
    static let pink    = Color(uiColor: UIColor(hex: 0xFA2D55))
    static let orange  = Color(uiColor: UIColor(hex: 0xFF9F0A))
}

// MARK: - Ortak görünümler

struct CardBackground: ViewModifier {
    var radius: CGFloat = 16
    var fill: Color = PP.card
    func body(content: Content) -> some View {
        content
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func ppCard(radius: CGFloat = 16, fill: Color = PP.card) -> some View {
        modifier(CardBackground(radius: radius, fill: fill))
    }

    func floatingShadow() -> some View {
        shadow(color: .black.opacity(0.22), radius: 12, x: 0, y: 4)
    }
}

/// Harita üzerindeki yuvarlak kontrol düğmesi
struct RoundIconButton: View {
    let icon: String
    var tint: Color = PP.text
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(PP.card)
                .clipShape(Circle())
                .floatingShadow()
        }
        .buttonStyle(PressableStyle())
    }
}

/// Basınca hafif küçülen düğme stili
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Arama kutusu
struct SearchField: View {
    @Binding var text: String
    var placeholder: String
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(PP.sub)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit(onSubmit)
                .foregroundStyle(PP.text)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(PP.sub)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(PP.cardHi)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Kişi fotoğrafı ya da baş harfler
struct Avatar: View {
    let name: String
    var imageData: Data? = nil
    var size: CGFloat = 44

    private static let palette: [Color] = [
        Color(uiColor: UIColor(hex: 0x5E81F4)), Color(uiColor: UIColor(hex: 0x2FB57A)),
        Color(uiColor: UIColor(hex: 0xF0774A)), Color(uiColor: UIColor(hex: 0xA25CF0)),
        Color(uiColor: UIColor(hex: 0xE5486B)), Color(uiColor: UIColor(hex: 0x2EA8C9)),
        Color(uiColor: UIColor(hex: 0xD9A021))
    ]

    private var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let s = parts.compactMap { $0.first.map(String.init) }.joined()
        return s.isEmpty ? "#" : s.uppercased(with: TR.locale)
    }

    private var color: Color {
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return Self.palette[sum % Self.palette.count]
    }

    var body: some View {
        Group {
            if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    color
                    Text(initials)
                        .font(.system(size: size * 0.36, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// Bölüm başlığı
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text.uppercased(with: TR.locale))
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(PP.sub)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Boş durum mesajı
struct EmptyHint: View {
    let icon: String
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 28)).foregroundStyle(PP.sub)
            Text(text).font(.subheadline).foregroundStyle(PP.sub).multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PP.accent)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

func openAppSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
    }
}
