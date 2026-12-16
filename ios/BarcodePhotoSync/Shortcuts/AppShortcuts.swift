import AppIntents

/// 注册给系统快捷指令的默认短语与图标
struct BarcodePhotoSyncShortcuts: AppShortcutsProvider {

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: UploadPhotosIntent(),
                    phrases: [
                        "用\(.applicationName)上传照片到Mac"
                    ],
                    shortTitle: "上传到 Mac",
                    systemImageName: "arrow.up.circle.fill")
    }
}
