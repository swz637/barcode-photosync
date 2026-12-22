import AVFoundation
import UIKit

/// 后置超广角优先的镜头选择策略。
///
/// 有超广角硬件的机型（例如 iPhone 15 Pro Max）始终直接使用
/// `builtInUltraWideCamera`，不会选用广角或前置镜头。
/// 老款无超广角机型才回退到后置广角，保证 App 仍可使用。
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

    /// 可手动切换的实体镜头：后置超广角、广角、长焦以及前置镜头。
    static func selectableOptions() -> [LensOption] {
        var options: [LensOption] = []

        if let ultraWide = AVCaptureDevice.default(.builtInUltraWideCamera,
                                                   for: .video,
                                                   position: .back) {
            options.append(LensOption(device: ultraWide, kind: .ultraWide))
        }
        if let wide = AVCaptureDevice.default(.builtInWideAngleCamera,
                                              for: .video,
                                              position: .back) {
            options.append(LensOption(device: wide, kind: .wide))
        }
        if let telephoto = AVCaptureDevice.default(.builtInTelephotoCamera,
                                                   for: .video,
                                                   position: .back) {
            options.append(LensOption(device: telephoto, kind: .telephoto))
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
            options.append(LensOption(device: fallback, kind: kind))
        }

        if let front = AVCaptureDevice.default(.builtInWideAngleCamera,
                                               for: .video,
                                               position: .front)
            ?? AVCaptureDevice.default(.builtInTrueDepthCamera,
                                       for: .video,
                                       position: .front) {
            options.append(LensOption(device: front, kind: .front))
        }

        var seen = Set<String>()
        return options.filter { option in
            seen.insert(option.device.uniqueID).inserted
        }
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
