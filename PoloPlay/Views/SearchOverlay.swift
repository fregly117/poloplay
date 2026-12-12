import SwiftUI
import MapKit

/// Hedef arama (ve Ev / İş adresi seçme)
struct SearchOverlay: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: NavigationEngine
    @EnvironmentObject var location: LocationService
    @FocusState private var focused: Bool

    private var placeholder: String {
        switch model.searchPurpose {
        case .navigate: return "Adres, yer ya da işletme ara"
        case .setHome: return "Ev adresini ara"
        case .setWork: return "İş adresini ara"
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(PP.sub)
                        TextField(placeholder, text: $nav.query)
                            .focused($focused)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit(submit)
                            .foregroundStyle(PP.text)
                        if !nav.query.isEmpty {
                            Button { nav.query = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(PP.sub)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 42)
                    .background(PP.cardHi)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button("Vazgeç") { close() }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PP.accent)
                }

                if model.searchPurpose == .navigate && nav.query.isEmpty {
                    quickRow
                }

                ScrollView {
                    LazyVStack(spacing: 0) {
                        if nav.query.trimmingCharacters(in: .whitespaces).isEmpty {
                            recentRows
                        } else {
                            completionRows
                        }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(12)
            .background(PP.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .floatingShadow()
            .padding(10)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { focused = true }
        }
    }

    // MARK: Hızlı hedefler

    private var quickRow: some View {
        HStack(spacing: 8) {
            QuickChip(icon: "house.fill", title: nav.home == nil ? "Ev ekle" : "Ev", tint: PP.accent) {
                if let home = nav.home { go(home) } else { model.searchPurpose = .setHome }
            }
            QuickChip(icon: "briefcase.fill", title: nav.work == nil ? "İş ekle" : "İş", tint: PP.orange) {
                if let work = nav.work { go(work) } else { model.searchPurpose = .setWork }
            }
            if location.parking != nil {
                QuickChip(icon: "car.fill", title: "Polo", tint: PP.green) {
                    close()
                    model.navigateToCar()
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var recentRows: some View {
        if nav.recents.isEmpty {
            Text(model.searchPurpose == .navigate ? "Son gidilen yerler burada görünür." : "Aramak için yazmaya başlayın.")
                .font(.subheadline)
                .foregroundStyle(PP.sub)
                .padding(.vertical, 18)
        } else {
            SectionTitle(text: "Son gidilenler").padding(.vertical, 6)
            ForEach(nav.recents) { place in
                ResultRow(icon: "clock.arrow.circlepath", title: place.name, subtitle: place.subtitle) {
                    pick(place)
                }
                .contextMenu {
                    Button { nav.home = place; model.showToast("Ev adresi kaydedildi") } label: {
                        Label("Ev olarak kaydet", systemImage: "house")
                    }
                    Button { nav.work = place; model.showToast("İş adresi kaydedildi") } label: {
                        Label("İş olarak kaydet", systemImage: "briefcase")
                    }
                    Button(role: .destructive) { nav.removeRecent(place) } label: {
                        Label("Listeden kaldır", systemImage: "trash")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var completionRows: some View {
        if nav.completions.isEmpty {
            Text("Sonuç aranıyor…")
                .font(.subheadline)
                .foregroundStyle(PP.sub)
                .padding(.vertical, 18)
        } else {
            ForEach(Array(nav.completions.enumerated()), id: \.offset) { _, c in
                ResultRow(icon: c.subtitle.isEmpty ? "magnifyingglass" : "mappin.circle.fill",
                          title: c.title, subtitle: c.subtitle) {
                    choose(c)
                }
                .contextMenu {
                    Button { save(c, home: true) } label: { Label("Ev olarak kaydet", systemImage: "house") }
                    Button { save(c, home: false) } label: { Label("İş olarak kaydet", systemImage: "briefcase") }
                }
            }
        }
    }

    // MARK: Eylemler

    private func close() {
        focused = false
        model.showSearch = false
        model.searchPurpose = .navigate
        nav.query = ""
    }

    private func go(_ place: SavedPlace) {
        close()
        model.navigate(to: place)
    }

    private func pick(_ place: SavedPlace) {
        switch model.searchPurpose {
        case .navigate: go(place)
        case .setHome:
            nav.home = place
            model.showToast("Ev adresi kaydedildi")
            close()
        case .setWork:
            nav.work = place
            model.showToast("İş adresi kaydedildi")
            close()
        }
    }

    private func choose(_ c: MKLocalSearchCompletion) {
        switch model.searchPurpose {
        case .navigate:
            close()
            nav.select(c)
        case .setHome:
            save(c, home: true)
            close()
        case .setWork:
            save(c, home: false)
            close()
        }
    }

    private func save(_ c: MKLocalSearchCompletion, home: Bool) {
        nav.resolve(c) { item in
            guard let item else { model.showToast("Konum bulunamadı"); return }
            var place = SavedPlace(item: item)
            if place.name.isEmpty || place.name == "Konum" { place.name = c.title }
            if home { nav.home = place } else { nav.work = place }
            model.showToast(home ? "Ev adresi kaydedildi" : "İş adresi kaydedildi")
        }
    }

    private func submit() {
        let q = nav.query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        if let first = nav.completions.first {
            choose(first)
            return
        }
        let purpose = model.searchPurpose
        close()
        nav.search(candidates: [q]) { item in
            guard let item else { model.showToast("\(q) bulunamadı"); return }
            switch purpose {
            case .navigate: nav.navigate(to: item)
            case .setHome: nav.home = SavedPlace(item: item); model.showToast("Ev adresi kaydedildi")
            case .setWork: nav.work = SavedPlace(item: item); model.showToast("İş adresi kaydedildi")
            }
        }
    }
}

struct QuickChip: View {
    let icon: String
    let title: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PP.text)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(PP.cardHi)
            .clipShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

struct ResultRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(PP.sub)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(PP.text)
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(PP.sub)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            Rectangle().fill(PP.line).frame(height: 0.5).padding(.leading, 40)
        }
    }
}
