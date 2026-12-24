import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        configureAppearance()
        removeLegacyPhotoMonitorState()
        return true
    }

    /// v2.3 的相册监听已移除，清理它留下的基线文件和偏好；照片文件不作处理。
    private func removeLegacyPhotoMonitorState() {
        let legacySeenURL = FileStorage.documentsURL.appendingPathComponent("photo-library-seen.json")
        try? FileManager.default.removeItem(at: legacySeenURL)
        UserDefaults.standard.removeObject(forKey: "settings.photoLibraryMonitorEnabled")
        UserDefaults.standard.removeObject(forKey: "settings.autoUploadImported")
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    /// 只有拍照 Tab 随系统自动旋转允许横屏，其余页面固定竖屏。
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        (window?.rootViewController as? MainTabBarController)?.supportedInterfaceOrientations ?? .portrait
    }

    private func configureAppearance() {
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithTransparentBackground()
        tabAppearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialLight)
        tabAppearance.backgroundColor = UIColor.white.withAlphaComponent(0.78)
        tabAppearance.shadowColor = AMTheme.separator

        let tabLayouts = [
            tabAppearance.stackedLayoutAppearance,
            tabAppearance.inlineLayoutAppearance,
            tabAppearance.compactInlineLayoutAppearance
        ]
        for layout in tabLayouts {
            layout.normal.iconColor = AMTheme.textSecondary
            layout.normal.titleTextAttributes = [
                .foregroundColor: AMTheme.textSecondary,
                .font: UIFont.systemFont(ofSize: 10, weight: .semibold)
            ]
            layout.selected.iconColor = AMTheme.accent
            layout.selected.titleTextAttributes = [
                .foregroundColor: AMTheme.accent,
                .font: UIFont.systemFont(ofSize: 10, weight: .bold)
            ]
            layout.normal.badgeBackgroundColor = AMTheme.accent
            layout.normal.badgeTextAttributes = [.foregroundColor: UIColor.white]
        }

        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithDefaultBackground()
        navAppearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialLight)
        navAppearance.backgroundColor = AMTheme.background.withAlphaComponent(0.9)
        navAppearance.shadowColor = .clear
        navAppearance.titleTextAttributes = [
            .foregroundColor: AMTheme.textPrimary,
            .font: AMTheme.navTitleFont
        ]
        navAppearance.largeTitleTextAttributes = [
            .foregroundColor: AMTheme.textPrimary,
            .font: AMTheme.displayFont(34)
        ]

        let transparentNav = UINavigationBarAppearance()
        transparentNav.configureWithTransparentBackground()
        transparentNav.titleTextAttributes = navAppearance.titleTextAttributes
        transparentNav.largeTitleTextAttributes = navAppearance.largeTitleTextAttributes

        let navigationBar = UINavigationBar.appearance()
        navigationBar.standardAppearance = navAppearance
        navigationBar.compactAppearance = navAppearance
        navigationBar.scrollEdgeAppearance = transparentNav
        navigationBar.compactScrollEdgeAppearance = transparentNav
        navigationBar.tintColor = AMTheme.accent
        navigationBar.prefersLargeTitles = true

        UIBarButtonItem.appearance().tintColor = AMTheme.accent
    }
}
