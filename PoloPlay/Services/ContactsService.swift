import Foundation
import Contacts
import UIKit
import Combine

struct PhoneNumber: Hashable {
    let label: String
    let number: String
}

struct ContactEntry: Identifiable, Hashable {
    let id: String
    let name: String
    let phones: [PhoneNumber]
    let thumbnail: Data?
    let searchKey: String

    /// Öncelik: cep / iPhone / mobil numarası
    var primaryPhone: PhoneNumber? {
        phones.first { p in
            let l = TR.fold(p.label)
            return l.contains("cep") || l.contains("mobil") || l.contains("iphone") || l.contains("mobile")
        } ?? phones.first
    }
}

struct RecentCall: Codable, Identifiable, Hashable {
    var id = UUID()
    let name: String
    let number: String
    let date: Date
}

/// Rehber, favoriler, uygulamadan yapılan son aramalar.
final class ContactsService: ObservableObject {
    @Published private(set) var contacts: [ContactEntry] = []
    @Published private(set) var favoriteIDs: [String] = []
    @Published private(set) var recents: [RecentCall] = []
    @Published private(set) var status: CNAuthorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
    @Published private(set) var loaded = false

    var favorites: [ContactEntry] {
        favoriteIDs.compactMap { id in contacts.first { $0.id == id } }
    }

    var hasAccess: Bool { status == .authorized || status.rawValue == 4 /* .limited (iOS 18) */ }

    private let store = CNContactStore()

    init() {
        favoriteIDs = UserDefaults.standard.stringArray(forKey: "phone.favorites") ?? []
        if let data = UserDefaults.standard.data(forKey: "phone.recents"),
           let list = try? JSONDecoder().decode([RecentCall].self, from: data) {
            recents = list
        }
    }

    func loadIfAuthorized() {
        if hasAccess { load() }
    }

    func requestAccess() {
        if hasAccess { load(); return }
        store.requestAccess(for: .contacts) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.status = CNContactStore.authorizationStatus(for: .contacts)
                if self.hasAccess { self.load() }
            }
        }
    }

    func load() {
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let keys: [CNKeyDescriptor] = [
                CNContactGivenNameKey as CNKeyDescriptor,
                CNContactFamilyNameKey as CNKeyDescriptor,
                CNContactNicknameKey as CNKeyDescriptor,
                CNContactOrganizationNameKey as CNKeyDescriptor,
                CNContactPhoneNumbersKey as CNKeyDescriptor,
                CNContactThumbnailImageDataKey as CNKeyDescriptor
            ]
            let request = CNContactFetchRequest(keysToFetch: keys)
            request.sortOrder = .userDefault
            var list: [ContactEntry] = []
            try? store.enumerateContacts(with: request) { c, _ in
                guard !c.phoneNumbers.isEmpty else { return }
                var name = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                if name.isEmpty { name = c.nickname.isEmpty ? c.organizationName : c.nickname }
                if name.isEmpty { name = c.phoneNumbers.first?.value.stringValue ?? "?" }
                let phones = c.phoneNumbers.map { lv -> PhoneNumber in
                    let label = lv.label.map { CNLabeledValue<NSString>.localizedString(forLabel: $0) } ?? "telefon"
                    return PhoneNumber(label: label, number: lv.value.stringValue)
                }
                let key = TR.normalizeName(name + " " + c.nickname)
                list.append(ContactEntry(id: c.identifier, name: name, phones: phones,
                                         thumbnail: c.thumbnailImageData, searchKey: key))
            }
            let result = list
            DispatchQueue.main.async {
                self.contacts = result
                self.loaded = true
            }
        }
    }

    // MARK: Favoriler

    func isFavorite(_ c: ContactEntry) -> Bool { favoriteIDs.contains(c.id) }

    func toggleFavorite(_ c: ContactEntry) {
        if let i = favoriteIDs.firstIndex(of: c.id) {
            favoriteIDs.remove(at: i)
        } else {
            favoriteIDs.append(c.id)
        }
        UserDefaults.standard.set(favoriteIDs, forKey: "phone.favorites")
    }

    // MARK: Arama

    func filtered(_ text: String) -> [ContactEntry] {
        let q = TR.normalizeName(text)
        guard !q.isEmpty else { return contacts }
        let digits = text.filter(\.isNumber)
        return contacts.filter { c in
            if c.searchKey.contains(q) { return true }
            if digits.count >= 3 { return c.phones.contains { $0.number.filter(\.isNumber).contains(digits) } }
            return false
        }
    }

    func call(_ number: String, name: String? = nil) {
        let cleaned = number.filter { $0.isNumber || $0 == "+" }
        guard !cleaned.isEmpty, let url = URL(string: "tel://\(cleaned)") else { return }
        UIApplication.shared.open(url)
        let entry = RecentCall(name: name ?? number, number: cleaned, date: Date())
        recents.insert(entry, at: 0)
        recents = Array(recents.prefix(30))
        if let data = try? JSONEncoder().encode(recents) {
            UserDefaults.standard.set(data, forKey: "phone.recents")
        }
    }

    func clearRecents() {
        recents = []
        UserDefaults.standard.removeObject(forKey: "phone.recents")
    }

    /// Sesli komuttaki ismi rehberle eşleştirir ("annemi", "ahmet'e", "Ahmet Yılmaz'ı").
    func bestMatch(for words: [String]) -> ContactEntry? {
        let spoken = words.map { TR.normalizeName($0) }.filter { !$0.isEmpty }
        guard !spoken.isEmpty else { return nil }
        let joined = spoken.joined(separator: " ")
        var best: ContactEntry?
        var bestScore = 0
        for c in contacts {
            let full = c.searchKey
            let parts = full.split(separator: " ").map(String.init)
            var score = 0
            if joined == full {
                score = 1000
            } else if full.count >= 3 && joined.hasPrefix(full) {
                score = 800 + full.count
            } else {
                var matched = 0
                for part in parts where part.count >= 2 {
                    if spoken.contains(where: { $0 == part }) { matched += 3 }
                    else if spoken.contains(where: { $0.hasPrefix(part) && $0.count - part.count <= 4 }) { matched += 2 }
                }
                if matched > 0 {
                    score = matched * 40 + (matched >= parts.count * 2 ? 30 : 0) + min(full.count, 20)
                }
            }
            if score > bestScore { bestScore = score; best = c }
        }
        return bestScore >= 80 ? best : nil
    }
}
