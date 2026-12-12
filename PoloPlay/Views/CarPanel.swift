import SwiftUI

/// Sol panel: hız, Polo görünümü (hareket ettikçe akan yol), müzik kartı.
struct CarPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var location: LocationService
    @EnvironmentObject var nav: NavigationEngine

    /// -1 sol, 1 sağ, 0 düz
    private var turnDirection: Int {
        let s = nav.maneuverSymbol
        if s.contains("left") { return -1 }
        if s.contains("right") { return 1 }
        return 0
    }

    var body: some View {
        VStack(spacing: 0) {
            SpeedHeader()
                .padding(.horizontal, 16)
                .padding(.top, 10)
            DrivingScene(speed: location.speedKmh,
                         navigating: nav.isNavigating,
                         turn: turnDirection,
                         turnProgress: max(0, min(1, 1 - nav.distanceToManeuver / 250)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { model.toggle(.car) }
                .onLongPressGesture(minimumDuration: 0.6) { model.saveParkingManually() }
            MiniPlayer()
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
        }
        .background(PP.panel.ignoresSafeArea())
    }
}

struct SpeedHeader: View {
    @EnvironmentObject var location: LocationService
    @EnvironmentObject var nav: NavigationEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if nav.isNavigating {
                Text(nav.upcomingInstruction)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PP.text.opacity(0.85))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: -2) {
                Text("\(Int(location.speedKmh.rounded()))")
                    .font(.system(size: 42, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PP.text)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.25), value: Int(location.speedKmh.rounded()))
                Text("KM/H")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(PP.sub)
            }
            Spacer()
            if nav.isNavigating {
                HStack(spacing: 8) {
                    Image(systemName: nav.maneuverSymbol)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(PP.accent)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(TR.distance(nav.distanceToManeuver))
                            .font(.system(size: 20, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(PP.text)
                        Text("Varış \(TR.time(nav.arrivalDate))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(PP.sub)
                    }
                }
            } else if !location.isAuthorized && location.authorization != .notDetermined {
                Button {
                    openAppSettings()
                } label: {
                    Label("Konum izni", systemImage: "location.slash.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PP.orange)
                }
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(TR.distance(location.tripDistance))
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(PP.text)
                    Text("Yolculuk")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PP.sub)
                }
            }
        }
    }
}

/// Polo'yu şeritli bir yolun üzerinde, hafif perspektifle gösterir. Hız arttıkça şeritler akar.
struct DrivingScene: View {
    let speed: Double
    var navigating = false
    var turn = 0
    var turnProgress: Double = 0
    @State private var phase = PhaseBox()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            // navigasyonda araç biraz küçülüp aşağı iner, önünde rota görünür
            let carH = min(h * 1.02, geo.size.width * 0.62 * (1300.0 / 640.0)) * (navigating ? 0.74 : 1)
            let carY = navigating ? h * 0.13 : 0
            let carW = carH * (640.0 / 1300.0)
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: speed < 1 && !navigating)) { timeline in
                    Canvas { ctx, size in
                        let offset = phase.advance(time: timeline.date.timeIntervalSinceReferenceDate, speed: speed)
                        RoadPainter.draw(in: &ctx, size: size, offset: offset, carWidth: carW, dark: scheme == .dark)
                        if navigating {
                            RoadPainter.drawRoute(in: &ctx, size: size, carWidth: carW, carHeight: carH,
                                                  carCenterY: size.height / 2 + carY,
                                                  turn: turn, progress: turnProgress)
                        }
                    }
                }
                .mask(
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.35),
                        .init(color: .black, location: 0.85),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                )

                Image("PoloTop")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: carW, height: carH)
                    .offset(y: carY)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.6 : 0.25), radius: 14, x: 0, y: 8)
            }
            .frame(width: geo.size.width, height: h)
            .rotation3DEffect(.degrees(14), axis: (x: 1, y: 0, z: 0), anchor: .center, perspective: 0.4)
        }
    }
}

/// Animasyon için biriken yol kaydırması (yeniden çizimler arasında korunur)
final class PhaseBox {
    private var last: TimeInterval?
    private(set) var value: CGFloat = 0

    func advance(time: TimeInterval, speed: Double) -> CGFloat {
        if let last {
            let dt = min(max(time - last, 0), 0.1)
            value += CGFloat(dt * speed * 3.2)
            if value > 6000 { value -= 6000 }
        }
        last = time
        return value
    }
}

enum RoadPainter {
    /// Polo'nun önünden çıkan mavi rota çizgisi; dönüşe yaklaştıkça o yöne kıvrılır
    static func drawRoute(in ctx: inout GraphicsContext, size: CGSize, carWidth: CGFloat, carHeight: CGFloat,
                          carCenterY: CGFloat, turn: Int, progress: Double) {
        let cx = size.width / 2
        let carFront = carCenterY - carHeight * 0.45
        let width = carWidth * 0.7
        var path = Path()
        path.move(to: CGPoint(x: cx, y: carCenterY))
        if turn == 0 || progress <= 0 {
            path.addLine(to: CGPoint(x: cx, y: -10))
        } else {
            let p = CGFloat(progress)
            // dönüş noktası araca yaklaştıkça aşağı iner
            let bendY = max(carFront - 8, carFront - (1 - p) * carFront * 0.9)
            let dir = CGFloat(turn)
            path.addLine(to: CGPoint(x: cx, y: bendY))
            path.addQuadCurve(to: CGPoint(x: cx + dir * size.width * 0.75, y: bendY - carHeight * 0.35),
                              control: CGPoint(x: cx, y: bendY - carHeight * 0.32))
        }
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        ctx.stroke(path, with: .linearGradient(
            Gradient(colors: [PP.accent.opacity(0.75), PP.accent.opacity(0.35)]),
            startPoint: CGPoint(x: cx, y: carCenterY), endPoint: CGPoint(x: cx, y: 0)), style: style)
    }

    static func draw(in ctx: inout GraphicsContext, size: CGSize, offset: CGFloat, carWidth: CGFloat, dark: Bool) {
        let cx = size.width / 2
        let lane = max(carWidth * 1.75, 60)
        let roadWidth = min(size.width * 1.1, lane * 3.2)
        let road = CGRect(x: cx - roadWidth / 2, y: 0, width: roadWidth, height: size.height)

        let surface = dark ? Color(white: 0.09) : Color(white: 0.80)
        let lineColor = dark ? Color(white: 0.42) : Color.white
        ctx.fill(Path(road), with: .color(surface))

        // dış kenar çizgileri
        for x in [cx - lane * 1.5, cx + lane * 1.5] {
            let r = CGRect(x: x - 1.5, y: 0, width: 3, height: size.height)
            ctx.fill(Path(r), with: .color(lineColor.opacity(0.9)))
        }

        // kesik şerit çizgileri
        let dash: CGFloat = 26, gap: CGFloat = 34, period = dash + gap
        let shift = offset.truncatingRemainder(dividingBy: period)
        for x in [cx - lane / 2, cx + lane / 2] {
            var y = -period + shift
            while y < size.height {
                let r = CGRect(x: x - 1.5, y: y, width: 3, height: dash)
                ctx.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(lineColor.opacity(0.8)))
                y += period
            }
        }
    }
}

/// Sol paneldeki müzik kartı
struct MiniPlayer: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var music: MediaHub

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Artwork(image: music.artwork, size: 46, radius: 8, source: music.source)
                VStack(alignment: .leading, spacing: 2) {
                    Text(music.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PP.text)
                        .lineLimit(1)
                    Text(music.subtitle)
                        .font(.system(size: 12))
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(PP.sub)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.toggle(.music) }

            if music.hasNowPlaying {
                ProgressBar(value: music.duration > 0 ? music.position / music.duration : 0)
                    .frame(height: 3)
            }

            HStack {
                Button { music.previous() } label: { controlIcon("backward.fill", 17) }
                Spacer()
                Button { music.togglePlay() } label: { controlIcon(playIcon, 22) }
                Spacer()
                Button { music.next() } label: { controlIcon("forward.fill", 17) }
            }
            .padding(.horizontal, 6)
            .buttonStyle(PressableStyle())
        }
        .padding(10)
        .ppCard(radius: 16)
    }

    private var playIcon: String {
        if !music.hasNowPlaying { return "playpause.fill" }
        return music.isPlaying ? "pause.fill" : "play.fill"
    }

    private func controlIcon(_ name: String, _ size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(PP.text)
            .frame(width: 58, height: 40)
            .contentShape(Rectangle())
    }
}

struct Artwork: View {
    let image: UIImage?
    var size: CGFloat
    var radius: CGFloat = 10
    var source: MediaSource = .appleMusic

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: source.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: source.icon)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct ProgressBar: View {
    let value: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(PP.line)
                Capsule().fill(PP.text.opacity(0.85))
                    .frame(width: geo.size.width * CGFloat(min(max(value, 0), 1)))
            }
        }
    }
}
