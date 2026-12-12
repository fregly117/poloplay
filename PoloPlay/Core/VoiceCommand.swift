import Foundation

/// Türkçe sesli komut çözümleyici.
/// Örnekler: "Annemi ara", "Ahmet'e mesaj at yoldayım", "Kadıköy'e git", "Eve git",
/// "Tarkan çal", "Sonraki şarkı", "Sesi aç", "Rotayı iptal et", "Ne kadar kaldı", "Arabam nerede".
enum VoiceCommand: Equatable {
    case cancelNavigation
    case volume(Float?)                       // nil = sessiz
    case call(words: [String], digits: String?)
    case message(words: [String], body: String)
    case goHome, goWork, goToCar
    case navigate(candidates: [String])
    case tripStatus
    case playMusic(term: String?)
    case pauseMusic, nextTrack, previousTrack, shuffle
    case time
    case unknown

    private static let callWords: Set<String> = ["ara", "arar", "arayin", "arayalim", "arasana", "aramak", "arayiver", "cevir"]
    private static let messageVerbs: Set<String> = ["at", "gonder", "yaz", "yolla", "atar", "gonderir", "yazar", "atsana", "gondersene"]
    private static let goWords: Set<String> = ["git", "gidelim", "gidiyorum", "gidiyoruz", "gotur", "goturur", "goturmek", "yonlendir"]
    private static let navWords: Set<String> = ["navigasyon", "navigasyonu", "rota", "rotasi", "tarif", "tarifi"]
    private static let navFiller: Set<String> = [
        "git", "gidelim", "gidiyorum", "gidiyoruz", "gotur", "goturur", "goturmek", "yonlendir", "beni", "bizi",
        "yol", "tarif", "tarifi", "navigasyon", "navigasyonu", "baslat", "rota", "rotasi", "olustur", "nasil",
        "giderim", "gideriz", "lutfen", "icin", "ver", "bana", "hadi", "haydi", "en", "yakin"
    ]
    private static let musicFiller: Set<String> = [
        "cal", "calar", "calsana", "calin", "ac", "acar", "acsana", "bana", "biraz", "sarki", "sarkisi", "sarkisini",
        "sarkilari", "sarkilarini", "muzik", "muzigi", "muzigini", "listesi", "listesini", "listemi", "calma",
        "lutfen", "bir", "dinle", "dinlet", "dinlemek", "istiyorum", "koy", "baslat", "oynat"
    ]
    private static let callFiller: Set<String> = ["beni", "lutfen", "misin", "musun", "bir", "telefon", "telefonla",
                                                  "hemen", "simdi", "icin", "bana"]

    static func parse(_ raw: String) -> VoiceCommand {
        let orig = TR.tokens(raw)                 // "kadıköy'e", "git"
        let fold = orig.map { TR.fold($0) }       // "kadikoye", "git"
        guard !fold.isEmpty else { return .unknown }
        let wordSet = Set(fold)
        let joined = " " + fold.joined(separator: " ") + " "
        func has(_ s: String) -> Bool { joined.contains(s) }
        func hasAny(_ words: Set<String>) -> Bool { !wordSet.isDisjoint(with: words) }

        // 1) Navigasyonu iptal
        if (has("iptal") || has("bitir") || has("kapat") || has("durdur") || has("sonlandir"))
            && (has("rota") || has("navigasyon") || has("yol tarif")) {
            return .cancelNavigation
        }

        // 2) Ses seviyesi
        if fold.contains(where: { $0.hasPrefix("ses") }) && !hasAny(callWords) {
            if has("sessiz") || has(" kapat") { return .volume(nil) }
            if has(" ac") || has("artir") || has("yukselt") || has("yukari") || has("arttir") { return .volume(0.125) }
            if has(" kis") || has("azalt") || has("dusur") || has("asagi") { return .volume(-0.125) }
        }

        // 3) Telefon araması
        if hasAny(callWords) {
            let words = zip(orig, fold).filter { !callWords.contains($0.1) && !callFiller.contains($0.1) }.map { $0.0 }
            let digits = raw.filter { $0.isNumber || $0 == "+" }
            if digits.filter(\.isNumber).count >= 3 { return .call(words: [], digits: digits) }
            return .call(words: words, digits: nil)
        }

        // 4) Mesaj
        if let mi = fold.firstIndex(where: { $0.hasPrefix("mesaj") }) {
            var recipient: [String] = []
            var bodyTokens: [String] = []
            if let di = fold.firstIndex(of: "diye"), di > 0 {
                // "Ahmet'e yoldayım diye mesaj at"
                recipient = [orig[0]]
                bodyTokens = Array(orig[1..<di])
            } else {
                recipient = Array(orig[..<mi])
                var start = mi + 1
                if start < fold.count && messageVerbs.contains(fold[start]) { start += 1 }
                if start < orig.count { bodyTokens = Array(orig[start...]) }
                if recipient.isEmpty, let first = bodyTokens.first {
                    // "Mesaj gönder Ahmet'e ..." → ilk kelime alıcı
                    recipient = [first]
                    bodyTokens = Array(bodyTokens.dropFirst())
                }
            }
            recipient = recipient.filter { !messageVerbs.contains(TR.fold($0)) }
            var body = bodyTokens.joined(separator: " ")
            if let first = body.first { body = String(first).uppercased(with: TR.locale) + body.dropFirst() }
            return .message(words: recipient, body: body)
        }

        // 5) Kalan süre
        if has("ne kadar kaldi") || has("kac dakika") || has("ne zaman varir") || has("varis") || has("kac km") {
            return .tripStatus
        }

        // 6) Araba / park
        if has("arabam nerede") || has("arabama") || has("park yer") || has("aracim nerede") || has("aracima") {
            return .goToCar
        }

        // 7) Navigasyon
        let wantsGo = hasAny(goWords) || hasAny(navWords)
        if (wordSet.contains("eve") || wordSet.contains("evime")) && (wantsGo || fold.count <= 2) { return .goHome }
        if (wordSet.contains("ise") || wordSet.contains("isyerine") || has("is yerine") || has("ofise")) && wantsGo { return .goWork }
        if wantsGo {
            let kept = zip(orig, fold).filter { !navFiller.contains($0.1) }.map { $0.0 }
            if !kept.isEmpty { return .navigate(candidates: destinationCandidates(kept)) }
        }

        // 8) Müzik
        if hasAny(["durdur", "duraklat", "sustur", "dur"]) || (has("kapat") && has("muzi")) { return .pauseMusic }
        if hasAny(["sonraki", "gec", "atla", "siradaki", "degistir", "ilerle"]) { return .nextTrack }
        if hasAny(["onceki", "geri", "bastan"]) { return .previousTrack }
        if hasAny(["karistir", "karisik"]) { return .shuffle }
        if hasAny(["cal", "calar", "calsana", "calin", "oynat", "dinlet", "dinle", "koy"]) || (wordSet.contains("ac") && has("muzi"))
            || hasAny(["devam"]) {
            let kept = zip(orig, fold).filter { !musicFiller.contains($0.1) && $0.1 != "devam" && $0.1 != "et" }.map { stripSuffix($0.0) }
            let term = kept.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            return .playMusic(term: term.isEmpty ? nil : term)
        }

        // 9) Saat
        if has("saat kac") || has("saat ne") { return .time }

        return .unknown
    }

    /// "kadıköy'e" → ["kadıköy", "kadıköye", ...]
    static func destinationCandidates(_ tokens: [String]) -> [String] {
        var result: [String] = []
        func add(_ s: String) {
            let t = s.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty && !result.contains(t) { result.append(t) }
        }
        let hadApostrophe = tokens.contains { $0.contains("'") }
        let apostropheStripped = tokens.map { t -> String in
            if let i = t.firstIndex(of: "'") { return String(t[..<i]) }
            return t
        }
        if hadApostrophe { add(apostropheStripped.joined(separator: " ")) }

        var suffixStripped = apostropheStripped
        if let last = suffixStripped.last {
            suffixStripped[suffixStripped.count - 1] = dropDative(last)
        }
        add(suffixStripped.joined(separator: " "))
        add(tokens.map { $0.replacingOccurrences(of: "'", with: "") }.joined(separator: " "))
        return result
    }

    /// Yönelme eki: "antalyaya" → "antalya", "kadıköye" → "kadıköy", "izmire" → "izmir"
    static func dropDative(_ word: String) -> String {
        let vowels: Set<Character> = ["a", "e", "ı", "i", "o", "ö", "u", "ü"]
        let chars = Array(word)
        guard chars.count > 4 else { return word }
        let n = chars.count
        if (word.hasSuffix("ya") || word.hasSuffix("ye")) && vowels.contains(chars[n - 3]) {
            return String(chars[0..<(n - 2)])
        }
        if (word.hasSuffix("a") || word.hasSuffix("e")) && !vowels.contains(chars[n - 2]) {
            var stem = String(chars[0..<(n - 1)])
            if stem.hasSuffix("ğ") { stem = String(stem.dropLast()) + "k" }   // benzinliğe → benzinlik
            return stem
        }
        return word
    }

    /// "tarkan'ı" → "tarkan"
    static func stripSuffix(_ word: String) -> String {
        if let i = word.firstIndex(of: "'") { return String(word[..<i]) }
        return word
    }
}
