import SwiftUI

/// Polo paneli: yolculuk bilgisayarı ve park yeri
struct CarInfoPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var location: LocationService
    @State private var confirmReset = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image("PoloTop")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 26, height: 54)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 56, height: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Volkswagen Polo")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(PP.text)
                    Text("2014 · Beyaz · Sunroof")
                        .font(.system(size: 11))
                        .foregroundStyle(PP.sub)
                }
                Spacer(minLength: 8)
                Text("Yolculuk · \(TR.dayTime(location.tripStart))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PP.sub)
                    .lineLimit(1)
                Button("Sıfırla") { confirmReset = true }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PP.accent)
            }

            HStack(spacing: 8) {
                StatTile(value: TR.distance(location.tripDistance), label: "Mesafe", icon: "road.lanes")
                StatTile(value: TR.duration(location.tripMovingTime), label: "Süre", icon: "timer")
                StatTile(value: "\(Int(location.tripAverageSpeed.rounded()))", label: "Ort. km/h",
                         icon: "gauge.with.dots.needle.33percent")
                StatTile(value: "\(Int(location.tripMaxSpeed.rounded()))", label: "Maks. km/h",
                         icon: "gauge.with.dots.needle.100percent")
            }

            parkingSection
            Spacer(minLength: 0)
        }
        .padding(12)
        .confirmationDialog("Yolculuk bilgileri sıfırlansın mı?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Sıfırla", role: .destructive) { location.resetTrip() }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    private var parkingSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "parkingsign.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(PP.accent)
            VStack(alignment: .leading, spacing: 1) {
                if let park = location.parking {
                    Text(park.address ?? "Park yeri kayıtlı")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PP.text)
                        .lineLimit(1)
                    Text(TR.dayTime(park.date))
                        .font(.system(size: 11))
                        .foregroundStyle(PP.sub)
                } else {
                    Text("Park yeri kayıtlı değil")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PP.text)
                        .lineLimit(1)
                    Text("Park edince kaydet")
                        .font(.system(size: 11))
                        .foregroundStyle(PP.sub)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if location.parking != nil {
                Button { location.clearParking() } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PP.red)
                        .frame(width: 38, height: 38)
                        .background(PP.card)
                        .clipShape(Circle())
                }
                .buttonStyle(PressableStyle())
                PillButton(title: "Polo'ya git", icon: "figure.walk", filled: true) {
                    model.closePanel()
                    model.navigateToCar()
                }
            }
            PillButton(title: location.parking == nil ? "Kaydet" : "Güncelle", icon: "mappin.and.ellipse",
                       filled: location.parking == nil) {
                if location.saveParking() {
                    model.showToast("Park yeri kaydedildi")
                } else {
                    model.showToast("Konum henüz alınamadı")
                }
            }
        }
        .padding(10)
        .ppCard(radius: 14, fill: PP.cardHi)
    }
}

struct StatTile: View {
    let value: String
    let label: String
    let icon: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PP.sub)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(PP.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PP.sub)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .ppCard(radius: 12, fill: PP.cardHi)
    }
}

struct PillButton: View {
    let title: String
    let icon: String
    var filled: Bool = true
    var tint: Color = PP.accent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(filled ? Color.white : PP.text)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(filled ? tint : PP.cardHi)
                .clipShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}
