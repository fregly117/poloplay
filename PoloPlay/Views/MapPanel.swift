import SwiftUI
import MapKit

/// Harita: konum takibi, rota, dönüş kartı, varış çubuğu, arama.
struct MapPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: NavigationEngine
    @EnvironmentObject var location: LocationService
    @AppStorage("map.satellite") private var satellite = false
    @AppStorage("map.traffic") private var traffic = true
    @AppStorage("voiceGuidance") private var voiceGuidance = true

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var following = true
    @State private var cameraHeading: Double = 0
    @State private var lastInteraction = Date.distantPast

    var body: some View {
        mapView
            .overlay { overlays }
            .clipped()
        .animation(.easeInOut(duration: 0.25), value: nav.isNavigating)
        .onReceive(location.$location.compactMap { $0 }) { loc in
            followCamera(loc)
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in autoReturn() }
        .onChange(of: nav.routeRevision) { _, _ in recenter() }
        .onChange(of: nav.isNavigating) { _, _ in recenter() }
    }

    // MARK: Harita

    private var mapStyle: MapStyle {
        satellite
            ? .hybrid(elevation: .realistic, showsTraffic: traffic)
            : .standard(elevation: .realistic, emphasis: .muted, showsTraffic: traffic)
    }

    private var mapView: some View {
        Map(position: $position) {
            if let loc = location.location {
                Annotation("", coordinate: loc.coordinate, anchor: .center) {
                    NavArrow(rotation: arrowHeading - cameraHeading)
                }
                .annotationTitles(.hidden)
            }
            if let route = nav.route {
                MapPolyline(route)
                    .stroke(PP.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            }
            if let dest = nav.destination {
                Marker(dest.name ?? "Hedef", systemImage: "flag.checkered", coordinate: dest.placemark.coordinate)
                    .tint(PP.red)
            }
            if let park = location.parking, !(nav.transport == .walking && nav.isNavigating) {
                Annotation("Polo", coordinate: park.coordinate) {
                    ParkPin()
                }
            }
        }
        .mapStyle(mapStyle)
        .onMapCameraChange(frequency: .continuous) { context in
            cameraHeading = context.camera.heading
        }
        .mapControls {
            MapCompass().mapControlVisibility(.hidden)
            MapPitchToggle().mapControlVisibility(.hidden)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in userMovedMap() })
        .simultaneousGesture(MagnifyGesture().onChanged { _ in userMovedMap() })
        .ignoresSafeArea(.container, edges: .trailing)
    }

    private var arrowHeading: Double {
        let moving = location.course >= 0 && location.speedKmh > 5
        if moving { return location.course }
        if nav.isNavigating && nav.routeBearing >= 0 { return nav.routeBearing }
        return max(location.course, 0)
    }

    private func userMovedMap() {
        following = false
        lastInteraction = Date()
    }

    /// Haritayı elle gezdikten sonra araca dönüş (Tesla gibi):
    /// navigasyonda 6 sn, normalde sürerken 10 sn dokunulmazsa.
    private func autoReturn() {
        guard !following, let loc = location.location else { return }
        let idle = Date().timeIntervalSince(lastInteraction)
        if (nav.isNavigating && idle > 6) || (!nav.isNavigating && location.speedKmh > 8 && idle > 10) {
            following = true
            followCamera(loc)
        }
    }

    private func followCamera(_ loc: CLLocation) {
        guard following else { return }
        let navigating = nav.isNavigating
        let speed = location.speedKmh
        let moving = location.course >= 0 && speed > 5

        if navigating {
            // Yön: giderken araç yönü, dururken rotanın yönü → gideceğin yol hep yukarıda
            let heading = moving ? location.course : (nav.routeBearing >= 0 ? nav.routeBearing : max(location.course, 0))
            // Yakınlık: hıza göre; dönüşe yaklaşırken yakınlaşır
            var distance: Double
            switch speed {
            case ..<30: distance = 420
            case ..<60: distance = 600
            case ..<90: distance = 850
            default: distance = 1200
            }
            if nav.distanceToManeuver < 250 { distance = min(distance, 380) }
            // Araç ekranın alt üçte birinde: kamera aracın önüne bakar
            let center = Self.offset(loc.coordinate, meters: distance * 0.12, bearing: heading)
            let camera = MapCamera(centerCoordinate: center, distance: distance, heading: heading, pitch: 60)
            withAnimation(.linear(duration: 0.9)) { position = .camera(camera) }
        } else {
            let heading = moving ? location.course : 0
            let camera = MapCamera(centerCoordinate: loc.coordinate, distance: 1800,
                                   heading: moving ? heading : 0, pitch: 0)
            withAnimation(.linear(duration: 0.9)) { position = .camera(camera) }
        }
    }

    private static func offset(_ c: CLLocationCoordinate2D, meters: Double, bearing: Double) -> CLLocationCoordinate2D {
        guard meters > 0 else { return c }
        let rad = bearing * .pi / 180
        let dLat = meters * cos(rad) / 111_320
        let dLon = meters * sin(rad) / (111_320 * max(cos(c.latitude * .pi / 180), 0.01))
        return CLLocationCoordinate2D(latitude: c.latitude + dLat, longitude: c.longitude + dLon)
    }

    private func showOverview() {
        guard let route = nav.route else { return }
        following = false
        let r = route.polyline.boundingMapRect
        let padded = r.insetBy(dx: -r.size.width * 0.25, dy: -r.size.height * 0.25)
        withAnimation(.easeInOut(duration: 0.6)) {
            position = .rect(padded)
        }
    }

    private func recenter() {
        following = true
        if let loc = location.location { followCamera(loc) }
    }

    // MARK: Üst katman

    private var overlays: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                if !nav.isNavigating {
                    SearchPill()
                }
                Spacer(minLength: 8)
                StatusPill()
            }
            .padding(10)

            Spacer(minLength: 0)

            if nav.isNavigating {
                HStack {
                    Spacer()
                    if !following {
                        RoundIconButton(icon: "location.fill", tint: PP.accent) { recenter() }
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                TripBar {
                    Menu {
                        Button {
                            voiceGuidance.toggle()
                            if !voiceGuidance { AudioRouter.shared.stopSpeaking() }
                        } label: {
                            Label(voiceGuidance ? "Sesli yönlendirmeyi kapat" : "Sesli yönlendirmeyi aç",
                                  systemImage: voiceGuidance ? "speaker.slash" : "speaker.wave.2")
                        }
                        Button { showOverview() } label: {
                            Label("Rotanın tamamını göster", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                        }
                        Button { satellite.toggle() } label: {
                            Label(satellite ? "Standart harita" : "Uydu görünümü", systemImage: "square.3.layers.3d")
                        }
                    } label: {
                        Image(systemName: voiceGuidance ? "ellipsis" : "speaker.slash.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(voiceGuidance ? PP.text : PP.red)
                            .frame(width: 44, height: 40)
                            .background(PP.cardHi)
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                HStack(alignment: .bottom) {
                    Spacer()
                    VStack(spacing: 10) {
                        RoundIconButton(icon: "square.3.layers.3d", tint: satellite ? PP.accent : PP.text) {
                            satellite.toggle()
                        }
                        if !following {
                            RoundIconButton(icon: "location.fill", tint: PP.accent) { recenter() }
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: following)
    }

}

/// Tesla tarzı kırmızı konum oku (dururken de yönü gösterir)
struct NavArrow: View {
    let rotation: Double

    var body: some View {
        ChevronShape()
            .fill(PP.red)
            .overlay(ChevronShape().stroke(.white, lineWidth: 2))
            .frame(width: 26, height: 30)
            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
            .rotationEffect(.degrees(rotation))
            .animation(.easeOut(duration: 0.5), value: rotation)
    }
}

/// Alt kenarı içe kavisli üçgen (Tesla imleci)
struct ChevronShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.26))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// Varış çubuğundaki küçük yuvarlak düğme
struct SmallMapButton: View {
    let icon: String
    var tint: Color = PP.text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(PP.cardHi)
                .clipShape(Circle())
        }
        .buttonStyle(PressableStyle())
    }
}

struct ParkPin: View {
    var body: some View {
        Image(systemName: "car.fill")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(PP.accent)
            .clipShape(Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(radius: 3)
    }
}

/// "Nereye gidiyoruz?" düğmesi
struct SearchPill: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: NavigationEngine

    var body: some View {
        Button {
            model.openSearch(.navigate)
        } label: {
            HStack(spacing: 8) {
                if nav.isCalculating {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PP.sub)
                }
                Text(nav.isCalculating ? "Rota hesaplanıyor…" : "Nereye gidiyoruz?")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(nav.isCalculating ? PP.text : PP.sub)
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .frame(maxWidth: 260, alignment: .leading)
            .background(PP.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .floatingShadow()
        }
        .buttonStyle(PressableStyle())
    }
}

/// Saat + dış sıcaklık
struct StatusPill: View {
    @EnvironmentObject var weather: WeatherService

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 10) {
                Text(TR.time(context.date))
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                if let t = weather.temperature {
                    HStack(spacing: 4) {
                        Image(systemName: weather.symbol)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 13))
                        Text("\(Int(t.rounded()))°")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
            }
            .foregroundStyle(PP.text)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(PP.card)
            .clipShape(Capsule())
            .floatingShadow()
        }
    }
}

/// Bir sonraki dönüş
struct TurnCard: View {
    @EnvironmentObject var nav: NavigationEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: nav.maneuverSymbol)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(PP.text)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(TR.distance(nav.distanceToManeuver))
                        .font(.system(size: 22, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(PP.text)
                    Text(nav.upcomingInstruction)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(PP.sub)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)

            if let after = nav.afterInstruction {
                Rectangle().fill(PP.line).frame(height: 0.5)
                HStack(spacing: 8) {
                    Text("Sonra")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PP.sub)
                    Image(systemName: NavigationEngine.symbol(for: after))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(PP.text)
                    Text(after)
                        .font(.system(size: 12))
                        .foregroundStyle(PP.sub)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .frame(maxWidth: 300, alignment: .leading)
        .background(PP.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .floatingShadow()
    }
}

/// Varış saati, kalan süre/mesafe, harita düğmeleri, bitir
struct TripBar<Buttons: View>: View {
    @EnvironmentObject var nav: NavigationEngine
    @ViewBuilder var buttons: () -> Buttons

    var body: some View {
        HStack(spacing: 0) {
            stat(TR.time(nav.arrivalDate), "varış")
            divider
            stat(TR.duration(nav.remainingTime), "kalan")
            divider
            stat(TR.distance(nav.remainingDistance), nav.transport == .walking ? "yürüyüş" : "mesafe")
            Spacer(minLength: 6)
            HStack(spacing: 6) { buttons() }
            Button {
                nav.end(announce: true)
            } label: {
                Text("Bitir")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(PP.red)
                    .clipShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .padding(.leading, 8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(PP.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .floatingShadow()
    }

    private var divider: some View {
        Rectangle().fill(PP.line).frame(width: 0.5, height: 28).padding(.horizontal, 9)
    }

    private func stat(_ value: String, _ label: String) -> some View {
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
    }
}
