import Foundation

/// Türkçe metin yardımcıları: küçük harfe çevirme, Türkçe karakter sadeleştirme, biçimlendirme.
enum TR {
    static let locale = Locale(identifier: "tr_TR")

    private static let foldMap: [Character: Character] = [
        "ç": "c", "ğ": "g", "ı": "i", "ö": "o", "ş": "s", "ü": "u",
        "â": "a", "î": "i", "û": "u"
    ]

    static func lower(_ s: String) -> String {
        s.lowercased(with: locale)
    }

    /// "Ayşegül'ü" -> "aysegulu"  (karşılaştırma için)
    static func fold(_ s: String) -> String {
        let lowered = lower(s)
        return String(lowered.compactMap { ch -> Character? in
            if ch == "'" || ch == "’" { return nil }
            return foldMap[ch] ?? ch
        })
    }

    /// Küçük harf, noktalama -> boşluk, kesme işareti korunur.
    static func tokens(_ s: String) -> [String] {
        let lowered = lower(s).replacingOccurrences(of: "’", with: "'")
        let cleaned = String(lowered.map { ch -> Character in
            (ch.isLetter || ch.isNumber || ch == "'") ? ch : " "
        })
        return cleaned.split(separator: " ").map(String.init)
    }

    /// İsim karşılaştırması için tam sadeleştirme: "Ahmet  Yılmaz" -> "ahmet yilmaz"
    static func normalizeName(_ s: String) -> String {
        let folded = fold(s)
        let cleaned = String(folded.map { ($0.isLetter || $0.isNumber) ? $0 : " " })
        return cleaned.split(separator: " ").joined(separator: " ")
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = "d MMM HH:mm"
        return f
    }()

    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
    static func dayTime(_ date: Date) -> String { dayFormatter.string(from: date) }

    static func decimal(_ value: Double, digits: Int = 1) -> String {
        String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// 350 m / 1,2 km  — spoken: "350 metre" / "1,2 kilometre"
    static func distance(_ meters: Double, spoken: Bool = false) -> String {
        let m = max(0, meters)
        if m < 1000 {
            let step: Double = m > 200 ? 50 : 10
            let rounded = Int((m / step).rounded() * step)
            return spoken ? "\(rounded) metre" : "\(rounded) m"
        }
        let km = m / 1000
        let text = km >= 10 ? "\(Int(km.rounded()))" : decimal(km)
        return spoken ? "\(text) kilometre" : "\(text) km"
    }

    /// 75 sn -> "1 dk", 3900 sn -> "1 sa 5 dk"
    static func duration(_ seconds: Double) -> String {
        let totalMin = max(0, Int((seconds / 60).rounded()))
        if totalMin < 60 { return "\(max(totalMin, seconds > 0 ? 1 : 0)) dk" }
        let h = totalMin / 60, m = totalMin % 60
        return m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"
    }

    static func spokenDuration(_ seconds: Double) -> String {
        let totalMin = max(1, Int((seconds / 60).rounded()))
        if totalMin < 60 { return "\(totalMin) dakika" }
        let h = totalMin / 60, m = totalMin % 60
        return m == 0 ? "\(h) saat" : "\(h) saat \(m) dakika"
    }
}
