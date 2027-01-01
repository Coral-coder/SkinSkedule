import SwiftUI

@main
struct SkinSkeduleApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .onChange(of: phase) { _, now in
                    if now != .active { store.flush() }
                }
        }
        #if os(macOS)
        .defaultSize(width: 900, height: 720)
        #endif
    }
}

/// Every screen a row or a calendar day can open.
enum Route: Hashable {
    case product(UUID)
    case day(String)
    case categories
    case settings
}

extension View {
    /// Teaches a navigation stack how to open each route.
    func appDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .product(let id): ProductDetailScreen(id: id)
            case .day(let day): DayScreen(day: day)
            case .categories: CategoriesScreen()
            case .settings: SettingsScreen()
            }
        }
    }

    /// A full-screen cover on the iPhone, a sheet on the Mac.
    func cover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        return fullScreenCover(isPresented: isPresented, content: content)
        #else
        return sheet(isPresented: isPresented, content: content)
        #endif
    }

    /// Gives a sheet a sensible size on the Mac. Does nothing on the iPhone.
    func macSheetSize(width: CGFloat = 520, height: CGFloat = 640) -> some View {
        #if os(macOS)
        return frame(minWidth: width, minHeight: height)
        #else
        return self
        #endif
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Group {
            if store.loaded {
                TabView {
                    NavigationStack { TodayTab().appDestinations() }
                        .tabItem { Label("Today", systemImage: "checklist") }
                    NavigationStack { CalendarScreen().appDestinations() }
                        .tabItem { Label("Calendar", systemImage: "calendar") }
                    NavigationStack { ProductsScreen().appDestinations() }
                        .tabItem { Label("Products", systemImage: "square.grid.2x2") }
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        #if os(iOS)
        .statusBarHidden(true)
        #endif
    }
}

/// Today's day screen. Moves on to the new day when the app is opened again after midnight.
struct TodayTab: View {
    @Environment(\.scenePhase) private var phase
    @State private var day = Day.today

    var body: some View {
        DayScreen(day: day)
            .id(day)
            .onChange(of: phase) { _, now in
                if now == .active { day = Day.today }
            }
    }
}
