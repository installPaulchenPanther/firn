import SwiftUI

@main
struct FirnApp: App {
    @StateObject private var daten = DatenStore()
    @StateObject private var lawine = LawinenDienst()

    init() {
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        nav.titleTextAttributes = [.foregroundColor: UIColor(Theme.text)]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor(Theme.text)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav

        let tab = UITabBarAppearance()
        tab.configureWithTransparentBackground()
        tab.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }

    var body: some Scene {
        WindowGroup {
            Hauptansicht()
                .environmentObject(daten)
                .environmentObject(lawine)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

struct Hauptansicht: View {
    @EnvironmentObject var daten: DatenStore
    @State private var tab = 0
    @State private var standortWunsch = 0
    var body: some View {
        TabView(selection: $tab) {
            KartenAnsicht(standortWunsch: standortWunsch)
                .tabItem { Label("Karte", systemImage: "map") }
                .tag(0)
            NavigationStack { TourenListe() }
                .tabItem { Label("Touren", systemImage: "figure.skiing.crosscountry") }
                .tag(1)
            NavigationStack { LawinenAnsicht() }
                .tabItem { Label("Lawine", systemImage: "exclamationmark.triangle") }
                .tag(2)
            NavigationStack { MehrAnsicht() }
                .tabItem { Label("Mehr", systemImage: "ellipsis.circle") }
                .tag(3)
        }
        .background(Theme.bg)
        // GPX aus anderen Apps ("Teilen > Firn" oder "Öffnen in Firn") gleich prüfen
        .onOpenURL { url in
            // Tippen auf das Widget: Karte am eigenen Standort
            if url.scheme == "firn" { tab = 0; standortWunsch += 1; return }
            guard url.pathExtension.lowercased() == "gpx" else { return }
            Task { if let t = await daten.gpxImportieren(von: url) { daten.zuOeffnen = t } }
        }
        .sheet(item: $daten.zuOeffnen) { t in
            NavigationStack { TourDetail(tour: t) }
        }
        .overlay {
            if daten.importLaeuft {
                VStack(spacing: 10) {
                    ProgressView().tint(Theme.text)
                    Text("Track wird geprüft …").font(.system(size: 14, weight: .semibold))
                }
                .padding(24)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.radiusM))
                .foregroundStyle(Theme.text)
            }
        }
    }
}
