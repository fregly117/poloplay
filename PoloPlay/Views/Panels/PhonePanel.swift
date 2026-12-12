import SwiftUI

/// Telefon: favoriler, son aramalar, kişiler, tuş takımı
struct PhonePanel: View {
    @EnvironmentObject var contacts: ContactsService
    @AppStorage("phone.tab") private var tab = 0

    var body: some View {
        VStack(spacing: 10) {
            Picker("", selection: $tab) {
                Text("Favoriler").tag(0)
                Text("Son").tag(1)
                Text("Kişiler").tag(2)
                Text("Tuşlar").tag(3)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if !contacts.hasAccess && tab != 3 {
                // (izin penceresi onAppear'da açılır)
                EmptyHint(icon: "person.crop.circle.badge.exclamationmark",
                          text: "Kişilere erişim izni gerekli.",
                          actionTitle: contacts.status == .notDetermined ? "İzin ver" : "Ayarları aç") {
                    if contacts.status == .notDetermined { contacts.requestAccess() } else { openAppSettings() }
                }
            } else {
                switch tab {
                case 0: FavoritesView()
                case 1: RecentCallsView()
                case 2: ContactsListView()
                default: KeypadView()
                }
            }
        }
        .onAppear { if contacts.status == .notDetermined { contacts.requestAccess() } }
    }
}

/// Bir kişiyi arar; birden çok numarası varsa seçtirir.
struct CallButtonModifier: ViewModifier {
    @EnvironmentObject var contacts: ContactsService
    let contact: ContactEntry
    @State private var choose = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture {
                if contact.phones.count > 1 { choose = true }
                else if let p = contact.phones.first { contacts.call(p.number, name: contact.name) }
            }
            .confirmationDialog(contact.name, isPresented: $choose, titleVisibility: .visible) {
                ForEach(contact.phones, id: \.self) { p in
                    Button("\(p.label): \(p.number)") { contacts.call(p.number, name: contact.name) }
                }
                Button("Vazgeç", role: .cancel) {}
            }
    }
}

extension View {
    func callsContact(_ c: ContactEntry) -> some View { modifier(CallButtonModifier(contact: c)) }
}

struct FavoritesView: View {
    @EnvironmentObject var contacts: ContactsService

    var body: some View {
        if contacts.favorites.isEmpty {
            EmptyHint(icon: "star", text: "Kişiler sekmesinde ★ simgesine dokunarak favori ekleyin.")
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 12)], spacing: 14) {
                    ForEach(contacts.favorites) { c in
                        VStack(spacing: 6) {
                            Avatar(name: c.name, imageData: c.thumbnail, size: 58)
                            Text(c.name.split(separator: " ").first.map(String.init) ?? c.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(PP.text)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .callsContact(c)
                        .contextMenu {
                            Button(role: .destructive) { contacts.toggleFavorite(c) } label: {
                                Label("Favorilerden çıkar", systemImage: "star.slash")
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
    }
}

struct RecentCallsView: View {
    @EnvironmentObject var contacts: ContactsService

    var body: some View {
        if contacts.recents.isEmpty {
            EmptyHint(icon: "clock", text: "PoloPlay'den yaptığın aramalar burada görünür.")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(contacts.recents) { r in
                        HStack(spacing: 12) {
                            Avatar(name: r.name, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(PP.text)
                                    .lineLimit(1)
                                Text(r.number)
                                    .font(.system(size: 12))
                                    .foregroundStyle(PP.sub)
                            }
                            Spacer()
                            Text(TR.dayTime(r.date))
                                .font(.system(size: 12))
                                .foregroundStyle(PP.sub)
                            Image(systemName: "phone.fill")
                                .foregroundStyle(PP.green)
                                .frame(width: 36, height: 36)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .onTapGesture { contacts.call(r.number, name: r.name) }
                    }
                    Button("Listeyi temizle", role: .destructive) { contacts.clearRecents() }
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.vertical, 14)
                }
            }
        }
    }
}

struct ContactsListView: View {
    @EnvironmentObject var contacts: ContactsService
    @State private var query = ""

    var body: some View {
        VStack(spacing: 8) {
            SearchField(text: $query, placeholder: "Kişi ara")
                .padding(.horizontal, 12)
            if !contacts.loaded {
                ProgressView().frame(maxHeight: .infinity)
            } else {
                let list = contacts.filtered(query)
                if list.isEmpty {
                    EmptyHint(icon: "person.crop.circle.badge.questionmark", text: "Kişi bulunamadı.")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(list) { c in
                                ContactRow(contact: c)
                            }
                        }
                    }
                    .scrollDismissesKeyboard(.immediately)
                }
            }
        }
    }
}

struct ContactRow: View {
    @EnvironmentObject var contacts: ContactsService
    let contact: ContactEntry

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: contact.name, imageData: contact.thumbnail, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.name)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(PP.text)
                    .lineLimit(1)
                Text(contact.primaryPhone?.number ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(PP.sub)
                    .lineLimit(1)
            }
            Spacer()
            Button { contacts.toggleFavorite(contact) } label: {
                Image(systemName: contacts.isFavorite(contact) ? "star.fill" : "star")
                    .font(.system(size: 17))
                    .foregroundStyle(contacts.isFavorite(contact) ? PP.orange : PP.sub)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Image(systemName: "phone.fill")
                .foregroundStyle(PP.green)
                .frame(width: 40, height: 40)
                .background(PP.green.opacity(0.14))
                .clipShape(Circle())
                .callsContact(contact)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

struct KeypadView: View {
    @EnvironmentObject var contacts: ContactsService
    @State private var number = ""

    private let keys: [[String]] = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["+", "0", "⌫"]]

    var body: some View {
        HStack(spacing: 16) {
            VStack(spacing: 8) {
                ForEach(keys, id: \.self) { row in
                    HStack(spacing: 8) {
                        ForEach(row, id: \.self) { key in
                            Button { tap(key) } label: {
                                Group {
                                    if key == "⌫" {
                                        Image(systemName: "delete.left").font(.system(size: 18, weight: .medium))
                                    } else {
                                        Text(key).font(.system(size: 22, weight: .medium))
                                    }
                                }
                                .foregroundStyle(PP.text)
                                .frame(width: 62, height: 40)
                                .background(PP.cardHi)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
            }

            VStack(spacing: 14) {
                Text(number.isEmpty ? "Numara" : number)
                    .font(.system(size: 24, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(number.isEmpty ? PP.sub : PP.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let match = matchedContact {
                    Text(match.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PP.accent)
                }
                Button {
                    contacts.call(number, name: matchedContact?.name)
                } label: {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(number.isEmpty ? PP.green.opacity(0.4) : PP.green)
                        .clipShape(Circle())
                }
                .disabled(number.isEmpty)
                .buttonStyle(PressableStyle())
            }
            .frame(maxWidth: .infinity)
        }
        .padding(12)
        .frame(maxHeight: .infinity)
    }

    private var matchedContact: ContactEntry? {
        let digits = number.filter(\.isNumber)
        guard digits.count >= 7 else { return nil }
        return contacts.contacts.first { c in
            c.phones.contains { $0.number.filter(\.isNumber).hasSuffix(String(digits.suffix(10))) }
        }
    }

    private func tap(_ key: String) {
        if key == "⌫" {
            if !number.isEmpty { number.removeLast() }
        } else if number.count < 20 {
            number += key
        }
    }
}
