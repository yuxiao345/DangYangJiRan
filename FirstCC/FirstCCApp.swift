import SwiftUI
@preconcurrency import CoreData
import CoreText
import UIKit

private struct SceneDelegateAdaptor: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        registerHomeScreenQuickActions()
        return true
    }

    /// 注册长按 App 图标弹出的快捷动作。
    ///
    /// 用动态注册（`shortcutItems`）而不是 Info.plist 的 `UIApplicationShortcutItems`：
    /// 标题直接走 `Localizable.xcstrings`，无需额外的 `InfoPlist.xcstrings`，
    /// 改文案也只需改一处。代价是新装用户首次启动前菜单里看不到该项。
    private func registerHomeScreenQuickActions() {
        let item = UIApplicationShortcutItem(
            type: QuickAction.addTransaction.typeIdentifier,
            localizedTitle: String(localized: "记一笔"),
            localizedSubtitle: nil,
            icon: UIApplicationShortcutIcon(type: .compose),
            userInfo: nil
        )
        UIApplication.shared.shortcutItems = [item]
        DiagnosticLog.log("AppDelegate: registered \(UIApplication.shared.shortcutItems?.count ?? 0) quick action(s)")
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    func application(
        _ application: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        let count = UserDefaults.standard.integer(forKey: "diag_appDelegateOpenURL") + 1
        UserDefaults.standard.set(count, forKey: "diag_appDelegateOpenURL")
        UserDefaults.standard.set(url.absoluteString, forKey: "diag_appDelegateOpenURLLast")

        DiagnosticLog.log("AppDelegate: openURL #\(count) url=\(url)")
        Logger.info("AppDelegate: openURL #\(count) url=\(url)")

        Task {
            for i in 1...10 {
                if let appContainer = AppContainer.shared {
                    await appContainer.handleShareURL(url)
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        return true
    }
}

private extension View {
    func attachSceneDelegate() -> some View {
        background(SceneDelegateAdaptor().frame(width: 0, height: 0))
    }
}


@main
struct FirstCCApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appContainer: AppContainer
    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .system
    @State private var storesLoaded = false

    init() {
        // 复用 App Intents 冷启动可能已经创建的容器，避免同一进程出现两个 AppContainer。
        _appContainer = State(initialValue: AppContainer.bootstrapSynchronously())

        let largeTitle = UIFont(name: "SpaceGrotesk-Bold", size: 34) ?? UIFont.systemFont(ofSize: 34, weight: .bold)
        let inlineTitle = UIFont(name: "SpaceGrotesk-SemiBold", size: 17) ?? UIFont.systemFont(ofSize: 17, weight: .semibold)
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: largeTitle]
        UINavigationBar.appearance().titleTextAttributes = [.font: inlineTitle]

        let tabBarItem = UIFont(name: "SpaceGrotesk-Regular", size: 10) ?? UIFont.systemFont(ofSize: 10)
        UITabBarItem.appearance().setTitleTextAttributes([.font: tabBarItem], for: .normal)

        let segmentFont = UIFont(name: "SpaceGrotesk-Medium", size: 13) ?? UIFont.systemFont(ofSize: 13, weight: .medium)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: segmentFont], for: .normal)
    }

    private var preferredScheme: ColorScheme? {
        switch appearanceMode {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }

    var body: some Scene {
        WindowGroup {
            if storesLoaded {
                RootView()
                    .environment(\.managedObjectContext, appContainer.viewContext)
                    .environment(appContainer)
                    .tint(Color.designAccentGreen)
                    .preferredColorScheme(preferredScheme)
                    .attachSceneDelegate()
                    .onOpenURL { url in
                        Task { await appContainer.handleShareURL(url) }
                    }
            } else {
                ProgressView("正在准备数据...")
                    .task {
                        do {
                            try await appContainer.loadStores()
                        } catch {
                            DiagnosticLog.log("loadStores FAILED: \(error.localizedDescription)")
                        }
                        storesLoaded = true
                    }
            }
        }
    }
}
