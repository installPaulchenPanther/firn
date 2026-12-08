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
                .onOpenURL { url in
                    if url.pathExtension.lowercased() == "json" { daten.importieren(von: url) }
                }
        }
    }
}

struct Hauptansicht: View {
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            KartenAnsicht()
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
    }
}
