import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = .light
        window.tintColor = AMTheme.accent
        window.rootViewController = MainTabBarController()
        window.makeKeyAndVisible()
        self.window = window

        TransferManager.shared.start()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        CaptureGroupWorkflow.reconcileIfGroupingDisabled()
        TransferManager.shared.resumePending()
    }
}
