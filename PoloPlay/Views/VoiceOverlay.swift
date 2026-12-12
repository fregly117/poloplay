import SwiftUI
import MessageUI

/// Sesli asistan katmanı
struct VoiceOverlay: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var voice: VoiceAssistant

    private let examples = ["“Annemi ara”", "“Kadıköy'e git”", "“Tarkan çal”", "“Ahmet'e mesaj at yoldayım”", "“Eve git”"]

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { model.cancelVoice() }

            VStack(spacing: 14) {
                Waveform(level: voice.level, active: voice.phase == .listening)
                    .frame(height: 46)

                Text(headline)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(PP.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity)

                if !voice.reply.isEmpty && !voice.transcript.isEmpty {
                    Text(voice.reply)
                        .font(.system(size: 15))
                        .foregroundStyle(PP.sub)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                }

                if voice.phase == .listening && voice.transcript.isEmpty && !voice.isDictation {
                    HStack(spacing: 8) {
                        ForEach(examples.prefix(3), id: \.self) { ex in
                            Text(ex)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(PP.sub)
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background(PP.cardHi)
                                .clipShape(Capsule())
                        }
                    }
                }

                if voice.phase == .listening {
                    HStack(spacing: 12) {
                        Button("İptal") { model.cancelVoice() }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PP.sub)
                            .frame(width: 110, height: 38)
                            .background(PP.cardHi)
                            .clipShape(Capsule())
                        Button("Bitti") { voice.finish() }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 110, height: 38)
                            .background(PP.accent)
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 520)
            .background(PP.card)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .floatingShadow()
            .padding(.bottom, 70)
            .padding(.horizontal, 20)
        }
    }

    private var headline: String {
        if !voice.transcript.isEmpty { return voice.transcript }
        if !voice.reply.isEmpty { return voice.reply }
        return voice.isDictation ? "Mesajınızı söyleyin…" : "Dinliyorum…"
    }
}

struct Waveform: View {
    let level: CGFloat
    let active: Bool
    private let weights: [CGFloat] = [0.35, 0.6, 0.85, 1.0, 0.85, 0.6, 0.35]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !active)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<weights.count, id: \.self) { i in
                    let wobble = CGFloat((sin(t * 7 + Double(i) * 0.9) + 1) / 2)
                    let base: CGFloat = active ? 0.15 + wobble * 0.15 : 0.12
                    let h = 8 + 38 * min(1, base + level * weights[i])
                    Capsule()
                        .fill(PP.accent)
                        .frame(width: 6, height: h)
                }
            }
            .animation(.easeOut(duration: 0.12), value: level)
        }
    }
}

/// iOS mesaj gönderme ekranı
struct MessageComposeView: UIViewControllerRepresentable {
    let recipients: [String]
    let body: String
    var onFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let vc = MFMessageComposeViewController()
        vc.recipients = recipients
        vc.body = body
        vc.messageComposeDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) {
            onFinish()
        }
    }
}
