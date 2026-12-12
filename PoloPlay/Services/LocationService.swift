import Foundation
import CoreLocation
import MapKit
import Combine

struct ParkingSpot: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var date: Date
    var address: String?

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    var mapItem: MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = "Polo"
        return item
    }

    private static let key = "car.parking"

    static func load() -> ParkingSpot? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ParkingSpot.self, from: data)
    }

    static func save(_ spot: ParkingSpot?) {
        if let spot, let data = try? JSONEncoder().encode(spot) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// GPS: hız, yön, yolculuk bilgisayarı ve park yeri.
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var location: CLLocation?
    @Published private(set) var speedKmh: Double = 0
    @Published private(set) var course: CLLocationDirection = -1
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined

    // Yolculuk bilgisayarı
    @Published private(set) var tripDistance: Double = 0      // metre
    @Published private(set) var tripMovingTime: Double = 0    // saniye
    @Published private(set) var tripMaxSpeed: Double = 0      // km/h
    @Published private(set) var tripStart = Date()

    @Published private(set) var parking: ParkingSpot?

    var onLocation: ((CLLocation) -> Void)?

    var tripAverageSpeed: Double {
        tripMovingTime > 30 ? tripDistance / tripMovingTime * 3.6 : 0
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastGood: CLLocation?
    private var lastSave = Date.distantPast
    private var started = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        authorization = manager.authorizationStatus
        loadTrip()
        parking = ParkingSpot.load()
    }

    func start() {
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse || status == .authorizedAlways {
            begin()
        }
    }

    private func begin() {
        guard !started else { return }
        started = true
        manager.allowsBackgroundLocationUpdates = true   // Info.plist: UIBackgroundModes → location
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if isAuthorized { begin() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for loc in locations { process(loc) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func process(_ loc: CLLocation) {
        guard loc.horizontalAccuracy >= 0 else { return }
        location = loc

        let raw = loc.speed >= 0 ? loc.speed * 3.6 : 0
        speedKmh = raw < 2 ? 0 : raw
        if loc.course >= 0 && raw > 5 { course = loc.course }

        if loc.horizontalAccuracy <= 50 {
            if let prev = lastGood {
                let d = loc.distance(from: prev)
                let dt = loc.timestamp.timeIntervalSince(prev.timestamp)
                if dt > 0 && dt < 30 && speedKmh > 3 && d < 400 {
                    tripDistance += d
                    tripMovingTime += dt
                }
            }
            lastGood = loc
            if speedKmh < 250 { tripMaxSpeed = max(tripMaxSpeed, speedKmh) }
        }

        if Date().timeIntervalSince(lastSave) > 15 { saveTrip() }
        onLocation?(loc)
    }

    // MARK: Yolculuk

    func resetTrip() {
        tripDistance = 0
        tripMovingTime = 0
        tripMaxSpeed = 0
        tripStart = Date()
        saveTrip()
    }

    private func saveTrip() {
        lastSave = Date()
        let d = UserDefaults.standard
        d.set(tripDistance, forKey: "trip.distance")
        d.set(tripMovingTime, forKey: "trip.time")
        d.set(tripMaxSpeed, forKey: "trip.max")
        d.set(tripStart.timeIntervalSince1970, forKey: "trip.start")
    }

    private func loadTrip() {
        let d = UserDefaults.standard
        tripDistance = d.double(forKey: "trip.distance")
        tripMovingTime = d.double(forKey: "trip.time")
        tripMaxSpeed = d.double(forKey: "trip.max")
        let start = d.double(forKey: "trip.start")
        tripStart = start > 0 ? Date(timeIntervalSince1970: start) : Date()
    }

    // MARK: Park yeri

    @discardableResult
    func saveParking() -> Bool {
        guard let loc = location else { return false }
        let spot = ParkingSpot(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude,
                               date: Date(), address: nil)
        parking = spot
        ParkingSpot.save(spot)
        geocoder.cancelGeocode()
        geocoder.reverseGeocodeLocation(loc, preferredLocale: TR.locale) { [weak self] marks, _ in
            guard let self, let mark = marks?.first else { return }
            let parts = [mark.thoroughfare, mark.subThoroughfare, mark.subLocality ?? mark.locality]
                .compactMap { $0 }.filter { !$0.isEmpty }
            var copy = spot
            copy.address = parts.isEmpty ? mark.name : parts.joined(separator: " ")
            let updated = copy
            DispatchQueue.main.async {
                guard self.parking?.date == updated.date else { return }
                self.parking = updated
                ParkingSpot.save(updated)
            }
        }
        return true
    }

    func clearParking() {
        parking = nil
        ParkingSpot.save(nil)
    }
}
