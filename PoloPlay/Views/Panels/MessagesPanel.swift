import SwiftUI

/// Mesajlar: kişi seç → hazır yanıt ya da sesle yaz → gönder
/// (iOS, uygulamaların gelen iMessage/SMS'leri okumasına izin vermez; gönderme tam çalışır.)
struct MessagesPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var contacts: ContactsService
    @EnvironmentObject var nav: NavigationEngine
    @State private var selected: ContactEntry?
    @State private var query = ""
    @State private var dictated = ""

    private var templates: [String] {
        var list: [String] = []
        if nav.isNavigating {
            list.append("Yoldayım, tahmini varış \(TR.time(nav.arrivalDate)) (\(TR.duration(nav.remainingTime))).")
        }
        list += [
            "Yoldayım, birazdan oradayım.",
            "Şu an araç kullanıyorum, sonra döneceğim.",
            "Trafikteyim, biraz gecikeceğim.",
            "Geldim, aşağıdayım.",
            "Tamam 👍"
        ]
        return list
    }

    var body: some View {
        HStack(spacing: 0) {
            recipientList
                .frame(width: 190)
            Rectangle().fill(PP.line).frame(width: 0.5)
            composeArea
                .frame(maxWidth: .infinity)
        }
        .onAppear { if contacts.status == .notDetermined { contacts.requestAccess() } }
    }

    // MARK: Alıcı

    private var recipientList: some View {
        VStack(spacing: 8) {
            SearchField(text: $query, placeholder: "Kişi ara")
            if !contacts.hasAccess {
                EmptyHint(icon: "person.crop.circle.badge.exclamationmark", text: "Kişi izni gerekli.",
                          actionTitle: "Ayarları aç") { openAppSettings() }
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        let favs = contacts.favorites
                        if query.isEmpty && !favs.isEmpty {
                            SectionTitle(text: "Favoriler").padding(.vertical, 4)
                            ForEach(favs) { c in recipientRow(c) }
                            SectionTitle(text: "Tüm kişiler").padding(.vertical, 4)
                        }
                        ForEach(contacts.filtered(query).prefix(150)) { c in recipientRow(c) }
                    }
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .padding(10)
    }

    private func recipientRow(_ c: ContactEntry) -> some View {
        Button {
            selected = c
        } label: {
            HStack(spacing: 8) {
                Avatar(name: c.name, imageData: c.thumbnail, size: 30)
                Text(c.name)
                    .font(.system(size: 14, weight: selected?.id == c.id ? .bold : .regular))
                    .foregroundStyle(PP.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(selected?.id == c.id ? PP.accent.opacity(0.15) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Metin

    private var composeArea: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                if let c = selected {
                    Avatar(name: c.name, imageData: c.thumbnail, size: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.name).font(.system(size: 15, weight: .bold)).foregroundStyle(PP.text).lineLimit(1)
                            .truncationMode(.tail)
                        Text(c.primaryPhone?.number ?? "").font(.system(size: 12)).foregroundStyle(PP.sub)
                    }
                } else {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 30))
                        .foregroundStyle(PP.sub)
                    Text("Kişi seç")
                        .font(.system(size: 15, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(PP.sub)
                }
                Spacer(minLength: 0)
                Button {
                    model.dictate { text in dictated = text }
                } label: {
                    Label("Sesle yaz", systemImage: "mic.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(PP.accent)
                        .clipShape(Capsule())
                }
                .buttonStyle(PressableStyle())
            }

            ScrollView {
                VStack(spacing: 6) {
                    if !dictated.isEmpty {
                        templateRow(dictated, highlighted: true)
                    }
                    ForEach(templates, id: \.self) { t in
                        templateRow(t, highlighted: false)
                    }
                }
            }
        }
        .padding(12)
    }

    private func templateRow(_ text: String, highlighted: Bool) -> some View {
        Button {
            model.compose(to: selected?.primaryPhone?.number, body: text)
        } label: {
            HStack(spacing: 10) {
                Text(text)
                    .font(.system(size: 14, weight: highlighted ? .semibold : .regular))
                    .foregroundStyle(PP.text)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(selected == nil ? PP.sub : PP.green)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(highlighted ? PP.accent.opacity(0.12) : PP.cardHi)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }
}
