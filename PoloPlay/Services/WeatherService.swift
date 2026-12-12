import Foundation
import CoreLocation
import Combine

/// Dış sıcaklık (Open-Meteo, ücretsiz, anahtarsız). 15 dakikada bir güncellenir.
final class WeatherService: ObservableObject {
    @Published private(set) var temperature: Double?
    @Published private(set) var symbol = "thermometer.medium"

    private var nextFetch = Date.distantPast
    private var loading = false

    private struct Response: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int?
        }
        let current: Current
    }

    func update(for location: CLLocation) {
        guard !loading, Date() >= nextFetch else { return }
        let c = location.coordinate
        let urlString = String(format: "https://api.open-meteo.com/v1/forecast?latitude=%.3f&longitude=%.3f&current=temperature_2m,weather_code,is_day",
                               c.latitude, c.longitude)
        guard let url = URL(string: urlString) else { return }
        loading = true
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let decoded = data.flatMap { try? JSONDecoder().decode(Response.self, from: $0) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.loading = false
                if let cur = decoded?.current {
                    self.temperature = cur.temperature_2m
                    self.symbol = Self.symbol(code: cur.weather_code, isDay: (cur.is_day ?? 1) == 1)
                    self.nextFetch = Date().addingTimeInterval(15 * 60)
                } else {
                    self.nextFetch = Date().addingTimeInterval(2 * 60)
                }
            }
        }.resume()
    }

    private static func symbol(code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}
