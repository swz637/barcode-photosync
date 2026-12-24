import AVFoundation
import UIKit

/// 扫码与拍照的后置相机选择策略。
///
/// 扫码仍优先直接使用 `builtInUltraWideCamera`。
/// 拍照的后置镜头优先使用 `builtInTripleCamera` / `builtInDualWideCamera`
/// 虚拟多摄，同一 input 内切 zoom factor；系统可在近距离时自动切到超广角做微距。
/// 没有虚拟多摄的旧设备才回退到实体镜头。
enum CameraLens {

    enum OptionKind {
        case ultraWide
        case wide
        case telephoto
        case front
    }

    struct LensOption {
        let device: AVCaptureDevice
        let kind: OptionKind
        /// 虚拟多摄设备上的 zoom factor；实体单摄为 1.0。
        let zoomFactor: CGFloat

        var selectorTitle: String {
            switch kind {
            case .ultraWide: return "0.5×"
            case .wide: return "1×"
            case .telephoto: return "长焦"
            case .front: return "前置"
            }
        }

        var title: String {
            switch kind {
            case .ultraWide: return "超广角 0.5×"
            case .wide: return "广角 1×"
            case .telephoto: return "长焦"
            case .front: return "前置镜头"
            }
        }
    }

    static func preferredBackDevice() -> AVCaptureDevice? {
        if let ultraWide = AVCaptureDevice.default(.builtInUltraWideCamera,
                                                   for: .video,
                                                   position: .back) {
            return ultraWide
        }
        if let wide = AVCaptureDevice.default(.builtInWideAngleCamera,
                                              for: .video,
                                              position: .back) {
            return wide
        }
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera],
            mediaType: .video,
            position: .back
        )
        return discovery.devices.first
    }

    static func isUltraWide(_ device: AVCaptureDevice) -> Bool {
        device.deviceType == .builtInUltraWideCamera
    }

    /// 可手动切换的镜头：后置超广角、广角、长焦以及前置镜头。
    static func selectableOptions() -> [LensOption] {
        var options = rearVirtualOptions()
        if options.isEmpty {
            options = physicalBackOptions()
        }

        if let front = AVCaptureDevice.default(.builtInWideAngleCamera,
                                               for: .video,
                                               position: .front)
            ?? AVCaptureDevice.default(.builtInTrueDepthCamera,
                                       for: .video,
                                       position: .front) {
            options.append(LensOption(device: front, kind: .front, zoomFactor: 1.0))
        }

        var seen = Set<String>()
        return options.filter { option in
            let key = "\(option.device.uniqueID)#\(option.zoomFactor)"
            return seen.insert(key).inserted
        }
    }

    /// 使用虚拟多摄设备：同一切换条在超广角/广角/长焦间切换，并允许系统自动切镜做微距。
    private static func rearVirtualOptions() -> [LensOption] {
        if let triple = AVCaptureDevice.default(.builtInTripleCamera,
                                                for: .video,
                                                position: .back) {
            return virtualOptions(for: triple, includeTelephoto: true)
        }
        if let dualWide = AVCaptureDevice.default(.builtInDualWideCamera,
                                                  for: .video,
                                                  position: .back) {
            return virtualOptions(for: dualWide, includeTelephoto: false)
        }
        return []
    }

    private static func virtualOptions(for device: AVCaptureDevice,
                                       includeTelephoto: Bool) -> [LensOption] {
        let switchFactors = device.virtualDeviceSwitchOverVideoZoomFactors
            .map { CGFloat(truncating: $0) }
            .sorted()
        guard let wideFactor = switchFactors.first, wideFactor > 0 else { return [] }

        var options: [LensOption] = []
        let minFactor = device.minAvailableVideoZoomFactor
        if minFactor < wideFactor - 0.001 {
            options.append(LensOption(device: device, kind: .ultraWide, zoomFactor: minFactor))
        }
        options.append(LensOption(device: device, kind: .wide, zoomFactor: wideFactor))
        if includeTelephoto,
           let teleFactor = switchFactors.dropFirst().last,
           teleFactor <= device.maxAvailableVideoZoomFactor + 0.001 {
            options.append(LensOption(device: device, kind: .telephoto, zoomFactor: teleFactor))
        }
        return options
    }

    /// 旧设备没有双/三摄虚拟设备时，退回实体镜头。
    private static func physicalBackOptions() -> [LensOption] {
        var options: [LensOption] = []

        if let ultraWide = AVCaptureDevice.default(.builtInUltraWideCamera,
                                                   for: .video,
                                                   position: .back) {
            options.append(LensOption(device: ultraWide, kind: .ultraWide, zoomFactor: 1.0))
        }
        if let wide = AVCaptureDevice.default(.builtInWideAngleCamera,
                                              for: .video,
                                              position: .back) {
            options.append(LensOption(device: wide, kind: .wide, zoomFactor: 1.0))
        }
        if let telephoto = AVCaptureDevice.default(.builtInTelephotoCamera,
                                                   for: .video,
                                                   position: .back) {
            options.append(LensOption(device: telephoto, kind: .telephoto, zoomFactor: 1.0))
        }

        if options.isEmpty, let fallback = preferredBackDevice() {
            let kind: OptionKind
            if fallback.deviceType == .builtInUltraWideCamera {
                kind = .ultraWide
            } else if fallback.deviceType == .builtInTelephotoCamera {
                kind = .telephoto
            } else {
                kind = .wide
            }
            options.append(LensOption(device: fallback, kind: kind, zoomFactor: 1.0))
        }
        return options
    }

    static func defaultOptionIndex(in options: [LensOption]) -> Int {
        options.firstIndex { $0.kind == .wide } ?? (options.isEmpty ? 0 : options.startIndex)
    }

    static func lensTitle(for device: AVCaptureDevice) -> String {
        isUltraWide(device) ? "超广角 0.5×" : "广角"
    }

    /// 镜头数值按系统相机的习惯展示：超广角最小光学倍率为 0.5×。
    static func zoomTitle(for device: AVCaptureDevice) -> String {
        let base: CGFloat = isUltraWide(device) ? 0.5 : 1.0
        let equivalent = base * device.videoZoomFactor
        return String(format: "%@ %.1f×", isUltraWide(device) ? "超广角" : "广角", equivalent)
    }
}
