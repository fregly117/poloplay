import SwiftUI

/// Polo paneli: yolculuk bilgisayarı ve park yeri
struct CarInfoPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var location: LocationService
    @State private var confirmReset = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 6) {
                Image("PoloTop")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 70, height: 142)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 142, height: 76)
                Text("Volkswagen Polo")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(PP.text)
                Text("2014 · Beyaz · Sunroof")
                    .font(.system(size: 12))
                    .foregroundStyle(PP.sub)
            }
            .frame(width: 150)
            .frame(maxHeight: .infinity)

            Rectangle().fill(PP.line).frame(width: 0.5)

            ScrollView {
                VStack(spacing: 14) {
                    tripSection
                    parkingSection
                }
                .padding(14)
            }
        }
        .confirmationDialog("Yolculuk bilgileri sıfırlansın mı?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Sıfırla", role: .destructive) { location.resetTrip() }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    private var tripSection: some View {
        VStack(spacing: 10) {
            HStack {
                SectionTitle(text: "Yolculuk · \(TR.dayTime(location.tripStart))")
                Button("Sıfırla") { confirmReset = true }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PP.accent)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                StatTile(value: TR.distance(location.tripDistance), label: "Mesafe", icon: "road.lanes")
                StatTile(value: TR.duration(location.tripMovingTime), label: "Sürüş süresi", icon: "timer")
                StatTile(value: "\(Int(location.tripAverageSpeed.rounded())) km/h", label: "Ortalama hız", icon: "gauge.with.dots.needle.33percent")
                StatTile(value: "\(Int(location.tripMaxSpeed.rounded())) km/h", label: "En yüksek hız", icon: "gauge.with.dots.needle.100percent")
            }
        }
    }

    private var parkingSection: some View {
        VStack(spacing: 10) {
            SectionTitle(text: "Park yeri")
            HStack(spacing: 12) {
                Image(systemName: "parkingsign.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(PP.accent)
                VStack(alignment: .leading, spacing: 2) {
                    if let park = location.parking {
                        Text(park.address ?? "Konum kaydedildi")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PP.text)
                            .lineLimit(2)
                        Text(TR.dayTime(park.date))
                            .font(.system(size: 12))
                            .foregroundStyle(PP.sub)
                    } else {
                        Text("Kayıtlı park yeri yok")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PP.text)
                        Text("Park ettiğinde kaydet, sonra yürüyerek bul.")
                            .font(.system(size: 12))
                            .foregroundStyle(PP.sub)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .ppCard(radius: 14, fill: PP.cardHi)

            HStack(spacing: 10) {
                PillButton(title: "Kaydet", icon: "mappin.and.ellipse", filled: location.parking == nil) {
                    if location.saveParking() {
                        model.showToast("Park yeri kaydedildi")
                    } else {
                        model.showToast("Konum henüz alınamadı")
                    }
                }
                if location.parking != nil {
                    PillButton(title: "Polo'ya git", icon: "figure.walk", filled: true) {
                        model.closePanel()
                        model.navigateToCar()
                    }
                    Button { location.clearParking() } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PP.red)
                            .frame(width: 36, height: 36)
                            .background(PP.cardHi)
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableStyle())
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PP.sub)
                .frame(width: 22)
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
        .padding(10)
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
                .foregroundStyle(filled ? Color.white : PP.text)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(filled ? tint : PP.cardHi)
                .clipShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}
