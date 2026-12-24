import UIKit

/// 底部 Tab 容器：扫码 / 拍照 / 传输 / 设置
final class MainTabBarController: UITabBarController {

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AMTheme.background
        tabBar.isTranslucent = true
        tabBar.tintColor = AMTheme.accentBright
        tabBar.unselectedItemTintColor = AMTheme.textSecondary
        tabBar.backgroundColor = .clear
        delegate = self

        viewControllers = [
            wrap(ScanViewController(), title: "扫码", image: "barcode.viewfinder"),
            wrap(CameraViewController(), title: "拍照", image: "camera.fill"),
            wrap(TransferViewController(), title: "传输", image: "arrow.up.circle.fill"),
            wrap(SettingsViewController(), title: "设置", image: "gearshape.fill")
        ]

        selectedIndex = 0

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(queueChanged),
                                               name: PhotoQueueStore.didChangeNotification,
                                               object: nil)
        updateTransferBadge()
    }

    /// 拍照页跟随系统自动旋转；其他 Tab 固定竖屏。
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        selectedIndex == 1 ? .allButUpsideDown : .portrait
    }

    private func wrap(_ controller: UIViewController, title: String, image: String) -> UINavigationController {
        let nav = UINavigationController(rootViewController: controller)
        nav.navigationBar.prefersLargeTitles = true
        controller.tabBarItem = UITabBarItem(title: title,
                                             image: UIImage(systemName: image),
                                             selectedImage: UIImage(systemName: image))
        return nav
    }

    @objc private func queueChanged() {
        updateTransferBadge()
    }

    /// 传输 Tab 显示未完成条数
    private func updateTransferBadge() {
        guard let items = tabBar.items, items.count > 2 else { return }
        let pending = PhotoQueueStore.shared.all().filter {
            $0.status == .collecting || $0.status == .waiting || $0.status == .uploading
        }.count
        items[2].badgeValue = pending > 0 ? "\(pending)" : nil
    }
}

extension MainTabBarController: UITabBarControllerDelegate {

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }

        // 从横屏拍照页离开时立即恢复竖屏。
        guard selectedIndex != 1,
              let windowScene = view.window?.windowScene,
              windowScene.interfaceOrientation.isLandscape else { return }
        windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
    }
}
