import Foundation
import MapKit
import CoreLocation
import Combine

struct SavedPlace: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var subtitle: String
    var latitude: Double
    var longitude: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    var mapItem: MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return item
    }

    init(item: MKMapItem) {
        name = item.name ?? "Konum"
        subtitle = item.placemark.title ?? ""
        latitude = item.placemark.coordinate.latitude
        longitude = item.placemark.coordinate.longitude
    }
}

/// Arama, rota ve adım adım sesli navigasyon (MapKit).
final class NavigationEngine: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    // Arama
    @Published var query = "" { didSet { updateCompleter() } }
    @Published private(set) var completions: [MKLocalSearchCompletion] = []

    // Rota
    @Published private(set) var route: MKRoute?
    @Published private(set) var destination: MKMapItem?
    @Published private(set) var transport: MKDirectionsTransportType = .automobile
    @Published private(set) var legIndex = 0
    @Published private(set) var distanceToManeuver: CLLocationDistance = 0
    @Published private(set) var remainingDistance: CLLocationDistance = 0
    @Published private(set) var remainingTime: TimeInterval = 0
    @Published private(set) var isCalculating = false
    /// Rotanın araçtan ileriye doğru yönü (derece, -1: bilinmiyor). Dururken kamerayı rotaya çevirmek için.
    @Published private(set) var routeBearing: Double = -1
    @Published private(set) var routeRevision = 0

    // Kayıtlı yerler
    @Published var home: SavedPlace? { didSet { Self.store(home, key: "nav.home") } }
    @Published var work: SavedPlace? { didSet { Self.store(work, key: "nav.work") } }
    @Published private(set) var recents: [SavedPlace] = []

    /// Sesli yönlendirme metni (AppModel bağlar)
    var speak: ((String) -> Void)?
    /// Kullanıcıya kısa bildirim (AppModel bağlar)
    var onMessage: ((String) -> Void)?

    var isNavigating: Bool { route != nil }
    var arrivalDate: Date { Date().addingTimeInterval(remainingTime) }

    var upcomingInstruction: String {
        guard let r = route else { return "" }
        let next = legIndex + 1
        if next < r.steps.count {
            let text = r.steps[next].instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return "Varış noktası"
    }

    var afterInstruction: String? {
        guard let r = route else { return nil }
        let i = legIndex + 2
        guard i < r.steps.count else { return nil }
        let text = r.steps[i].instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    var maneuverSymbol: String {
        guard let r = route else { return "arrow.up" }
        if legIndex + 1 >= r.steps.count { return "flag.checkered" }
        return Self.symbol(for: upcomingInstruction)
    }

    private let completer = MKLocalSearchCompleter()
    private var lastLocation: CLLocation?
    private var lastRegionUpdate = Date.distantPast

    // Rota geometrisi (metre cinsinden rota boyunca mesafe)
    private var points: [MKMapPoint] = []
    private var cumulative: [Double] = []
    private var legEndIndex: [Int] = []
    private var lastSegment = 0

    private var announced: Set<String> = []
    private var offRouteCount = 0
    private var lastReroute = Date.distantPast

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        home = Self.load("nav.home")
        work = Self.load("nav.work")
        recents = Self.loadRecents()
    }

    // MARK: Arama

    private func updateCompleter() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            completer.cancel()
            completions = []
        } else {
            completer.queryFragment = q
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        completions = Array(completer.results.prefix(12))
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        completions = []
    }

    private func searchRegion() -> MKCoordinateRegion? {
        guard let loc = lastLocation else { return nil }
        return MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 120_000, longitudinalMeters: 120_000)
    }

    /// Öneriyi gerçek konuma çevirir.
    func resolve(_ completion: MKLocalSearchCompletion, done: @escaping (MKMapItem?) -> Void) {
        let request = MKLocalSearch.Request(completion: completion)
        if let region = searchRegion() { request.region = region }
        MKLocalSearch(request: request).start { response, _ in
            DispatchQueue.main.async { done(response?.mapItems.first) }
        }
    }

    /// Serbest metin araması; bulamazsa sıradaki adayı dener.
    func search(candidates: [String], done: @escaping (MKMapItem?) -> Void) {
        let list = candidates.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = list.first else { done(nil); return }
        let rest = Array(list.dropFirst())
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = first
        if let region = searchRegion() { request.region = region }
        MKLocalSearch(request: request).start { [weak self] response, _ in
            DispatchQueue.main.async {
                if let item = response?.mapItems.first {
                    done(item)
                } else if let self, !rest.isEmpty {
                    self.search(candidates: rest, done: done)
                } else {
                    done(nil)
                }
            }
        }
    }

    func select(_ completion: MKLocalSearchCompletion) {
        isCalculating = true
        resolve(completion) { [weak self] item in
            guard let self else { return }
            if let item {
                self.navigate(to: item)
            } else {
                self.isCalculating = false
                self.onMessage?("Konum bulunamadı")
            }
        }
    }

    // MARK: Rota

    func navigate(to item: MKMapItem, transport: MKDirectionsTransportType = .automobile, isReroute: Bool = false) {
        let request = MKDirections.Request()
        if let loc = lastLocation, isReroute {
            let src = MKMapItem(placemark: MKPlacemark(coordinate: loc.coordinate))
            request.source = src
        } else {
            request.source = MKMapItem.forCurrentLocation()
        }
        request.destination = item
        request.transportType = transport
        request.requestsAlternateRoutes = false
        isCalculating = true
        MKDirections(request: request).calculate { [weak self] response, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isCalculating = false
                guard let r = response?.routes.first else {
                    if !isReroute { self.onMessage?("Rota oluşturulamadı") }
                    return
                }
                self.transport = transport
                self.destination = item
                self.apply(r)
                if isReroute {
                    self.speak?("Rota yeniden hesaplandı.")
                } else {
                    self.addRecent(item)
                    self.routeRevision += 1
                    let name = item.name ?? "Hedef"
                    self.speak?("\(name) için rota hazır. \(TR.distance(r.distance, spoken: true)), yaklaşık \(TR.spokenDuration(r.expectedTravelTime)).")
                }
                if let loc = self.lastLocation { self.update(location: loc) }
            }
        }
    }

    func end(announce: Bool = false) {
        routeBearing = -1
        route = nil
        destination = nil
        points = []
        cumulative = []
        legEndIndex = []
        announced = []
        legIndex = 0
        distanceToManeuver = 0
        remainingDistance = 0
        remainingTime = 0
        if announce { speak?("Navigasyon sonlandırıldı.") }
    }

    private func apply(_ r: MKRoute) {
        route = r
        points = Self.mapPoints(of: r.polyline)
        var cum = [Double](repeating: 0, count: points.count)
        if points.count > 1 {
            for i in 1..<points.count { cum[i] = cum[i - 1] + points[i - 1].distance(to: points[i]) }
        }
        cumulative = cum

        // Her adımın bittiği noktanın rota üzerindeki indeksi
        var ends: [Int] = []
        var from = 0
        for step in r.steps {
            let stepPts = Self.mapPoints(of: step.polyline)
            guard let target = stepPts.last, !points.isEmpty else { ends.append(from); continue }
            var best = from
            var bestD = Double.greatestFiniteMagnitude
            var j = from
            while j < points.count {
                let d = points[j].distance(to: target)
                if d < bestD { bestD = d; best = j }
                if bestD < 0.5 && d > 200 { break }
                j += 1
            }
            ends.append(best)
            from = best
        }
        if !ends.isEmpty { ends[ends.count - 1] = max(0, points.count - 1) }
        legEndIndex = ends

        lastSegment = 0
        legIndex = 0
        announced = []
        offRouteCount = 0
        remainingDistance = r.distance
        remainingTime = r.expectedTravelTime
        distanceToManeuver = ends.first.map { cum.isEmpty ? 0 : cum[$0] } ?? r.distance
    }

    // MARK: Konum güncellemesi (her GPS ölçümünde)

    func update(location: CLLocation) {
        lastLocation = location
        if Date().timeIntervalSince(lastRegionUpdate) > 60 {
            lastRegionUpdate = Date()
            completer.region = MKCoordinateRegion(center: location.coordinate,
                                                  latitudinalMeters: 60_000, longitudinalMeters: 60_000)
        }
        guard let r = route, points.count > 1, !legEndIndex.isEmpty, let p = project(location) else { return }

        // Rotadan çıkma → yeniden hesapla
        if p.offset > (transport == .walking ? 40 : 60) && location.horizontalAccuracy < 35 {
            offRouteCount += 1
            if offRouteCount >= 4, Date().timeIntervalSince(lastReroute) > 12, let dest = destination {
                lastReroute = Date()
                offRouteCount = 0
                navigate(to: dest, transport: transport, isReroute: true)
            }
        } else {
            offRouteCount = 0
        }

        let total = cumulative.last ?? r.distance
        let remaining = max(0, total - p.along)
        remainingDistance = remaining
        remainingTime = r.expectedTravelTime * remaining / max(total, 1)

        // Varış
        if remaining < (transport == .walking ? 15 : 30) {
            let name = destination?.name ?? "Hedefinize"
            speak?(name == "Hedefinize" ? "Hedefinize ulaştınız." : "\(name) noktasına ulaştınız.")
            end()
            return
        }

        // Hangi adımdayız
        var leg = legEndIndex.count - 1
        for (i, e) in legEndIndex.enumerated() where e > p.segment {
            leg = i
            break
        }
        // sıfır uzunluklu başlangıç adımlarını atla
        while leg < legEndIndex.count - 1 && cumulative[legEndIndex[leg]] - p.along < 1 { leg += 1 }

        if leg != legIndex { legIndex = leg }
        routeBearing = bearingAhead(fromSegment: p.segment, along: p.along)
        let endIdx = legEndIndex[min(leg, legEndIndex.count - 1)]
        distanceToManeuver = max(0, cumulative[endIdx] - p.along)

        announce(speedKmh: max(0, location.speed * 3.6))
    }

    private func announce(speedKmh: Double) {
        guard route != nil else { return }
        let d = distanceToManeuver
        let walking = transport == .walking
        let far: Double = walking ? 120 : (speedKmh > 80 ? 1200 : 600)
        let near: Double = walking ? 25 : max(70, speedKmh / 3.6 * 7)
        let instruction = upcomingInstruction
        let key = "\(legIndex)"

        if d <= near {
            if !announced.contains(key + "n") {
                announced.insert(key + "n")
                announced.insert(key + "f")
                speak?(instruction)
            }
        } else if d <= far {
            if !announced.contains(key + "f") && d > near * 1.8 {
                announced.insert(key + "f")
                speak?("\(TR.distance(d, spoken: true)) sonra, \(instruction)")
            }
        } else if !announced.contains(key + "c") && d > 2000 {
            announced.insert(key + "c")
            if legIndex > 0 { speak?("\(TR.distance(d, spoken: true)) boyunca devam edin.") }
        }
    }

    /// Konumu rotaya izdüşürür: (segment indeksi, rota başından mesafe, rotaya uzaklık)
    private func project(_ location: CLLocation) -> (segment: Int, along: Double, offset: Double)? {
        let target = MKMapPoint(location.coordinate)
        let n = points.count
        guard n > 1 else { return nil }

        func scan(_ lo: Int, _ hi: Int) -> (Int, Double, Double) {
            var bestSeg = lo, bestAlong = 0.0, bestD = Double.greatestFiniteMagnitude
            var i = lo
            while i < hi {
                let a = points[i], b = points[i + 1]
                let dx = b.x - a.x, dy = b.y - a.y
                let len2 = dx * dx + dy * dy
                var t = len2 > 0 ? ((target.x - a.x) * dx + (target.y - a.y) * dy) / len2 : 0
                t = min(max(t, 0), 1)
                let proj = MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)
                let d = proj.distance(to: target)
                if d < bestD {
                    bestD = d
                    bestSeg = i
                    bestAlong = cumulative[i] + t * (cumulative[i + 1] - cumulative[i])
                }
                i += 1
            }
            return (bestSeg, bestAlong, bestD)
        }

        let lo = max(0, lastSegment - 15)
        let hi = min(n - 1, lastSegment + 600)
        var result = scan(lo, hi)
        if result.2 > 80 { result = scan(0, n - 1) }
        lastSegment = result.0
        return (result.0, result.1, result.2)
    }

    /// İzdüşüm noktasından ~40 m ilerideki rota noktasına olan yön
    private func bearingAhead(fromSegment seg: Int, along: Double) -> Double {
        guard seg < points.count - 1 else { return -1 }
        let startPoint = points[seg]
        var j = seg + 1
        while j < points.count - 1 && cumulative[j] - along < 40 { j += 1 }
        let a = startPoint.coordinate, b = points[j].coordinate
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let deg = atan2(y, x) * 180 / .pi
        return deg < 0 ? deg + 360 : deg
    }

    // MARK: Yardımcılar

    static func mapPoints(of polyline: MKPolyline) -> [MKMapPoint] {
        let n = polyline.pointCount
        guard n > 0 else { return [] }
        let ptr = polyline.points()
        return (0..<n).map { ptr[$0] }
    }

    static func symbol(for instruction: String) -> String {
        let t = TR.fold(instruction)
        if t.contains("u donus") || t.contains("u-donus") || t.contains("u-turn") { return "arrow.uturn.down" }
        if t.contains("varis") || t.contains("hedef") || t.contains("arrive") || t.contains("destination") {
            return "flag.checkered"
        }
        if t.contains("donel") || t.contains("kavsag") || t.contains("roundabout") {
            return "arrow.triangle.turn.up.right.circle"
        }
        let left = t.contains("sola") || t.contains("solda") || t.contains("sol ") || t.contains("left")
        let right = t.contains("saga") || t.contains("sagda") || t.contains("sag ") || t.contains("right")
        let slight = t.contains("hafif") || t.contains("slight") || t.contains("keep") || t.contains("seridi")
            || t.contains("cikis") || t.contains("exit") || t.contains("bagl")
        if left { return slight ? "arrow.up.left" : "arrow.turn.up.left" }
        if right { return slight ? "arrow.up.right" : "arrow.turn.up.right" }
        return "arrow.up"
    }

    private func addRecent(_ item: MKMapItem) {
        let place = SavedPlace(item: item)
        var list = recents.filter {
            !($0.name == place.name && abs($0.latitude - place.latitude) < 0.0005 && abs($0.longitude - place.longitude) < 0.0005)
        }
        list.insert(place, at: 0)
        recents = Array(list.prefix(10))
        if let data = try? JSONEncoder().encode(recents) {
            UserDefaults.standard.set(data, forKey: "nav.recents")
        }
    }

    func removeRecent(_ place: SavedPlace) {
        recents.removeAll { $0.id == place.id }
        if let data = try? JSONEncoder().encode(recents) {
            UserDefaults.standard.set(data, forKey: "nav.recents")
        }
    }

    private static func loadRecents() -> [SavedPlace] {
        guard let data = UserDefaults.standard.data(forKey: "nav.recents") else { return [] }
        return (try? JSONDecoder().decode([SavedPlace].self, from: data)) ?? []
    }

    private static func store(_ place: SavedPlace?, key: String) {
        if let place, let data = try? JSONEncoder().encode(place) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private static func load(_ key: String) -> SavedPlace? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SavedPlace.self, from: data)
    }
}
