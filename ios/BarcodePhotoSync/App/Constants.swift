import Foundation
import CoreGraphics
import AVFoundation
import Vision

/// 全局可调参数，所有魔法数字集中在此
enum Constants {

    // MARK: - 网络

    static let defaultMacPort = 8765
    static let connectTimeout: TimeInterval = 5
    static let requestTimeout: TimeInterval = 30
    static let pingTimeout: TimeInterval = 5

    /// 上传接口路径
    static let uploadPath = "upload"
    /// 健康检查路径
    static let pingPath = "ping"

    // MARK: - 扫码

    static let scanFrameWidth: CGFloat = 304
    static let scanFrameHeight: CGFloat = 168
    static let scanFrameCornerRadius: CGFloat = 28
    static let scanFrameBorderWidth: CGFloat = 3

    /// 扫码历史条数上限
    static let historyLimit = 20

    /// 相机实时扫码支持的一维码 / 二维码类型
    static let supportedMetadataTypes: [AVMetadataObject.ObjectType] = [
        .ean13, .ean8, .upce, .code128, .code39, .itf14, .interleaved2of5, .qr
    ]

    /// 相册静态图识别支持的码制（与相机保持一致）
    static let supportedLevelSymbologies: [VNBarcodeSymbology] = [
        .ean13, .ean8, .upce, .code128, .code39, .itf14, .qr
    ]

    // MARK: - 拍照与队列

    /// 队列条数上限
    static let queueLimit = 200
    /// 失败重试次数上限
    static let maxRetryCount = 3
    /// 每次重试前的等待秒数
    static let retryDelays: [TimeInterval] = [2, 5, 10]

    /// 上传前压缩：长边上限
    static let compressMaxDimension: CGFloat = 2048
    /// 上传前压缩：JPEG 质量
    static let jpegQuality: CGFloat = 0.85
    /// 缩略图尺寸
    static let thumbnailSize = CGSize(width: 200, height: 200)
    /// 缩略图质量
    static let thumbnailQuality: CGFloat = 0.7

    // MARK: - 快捷指令

    /// 快捷指令单次最多直传张数，超出部分入队等 App 续传
    static let intentMaxDirectUploadCount = 10
    /// 快捷指令内单次上传的时间预算（秒），避免被系统掐断
    static let intentTimeBudget: TimeInterval = 20
}
