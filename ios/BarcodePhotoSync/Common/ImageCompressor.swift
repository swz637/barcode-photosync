import UIKit

/// 上传前图片压缩：长边裁剪到上限，不放大
enum ImageCompressor {

    static func resize(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let maxSide = max(image.size.width, image.size.height)
        guard maxSide > maxDimension, maxSide > 0 else { return image }

        let scale = maxDimension / maxSide
        let newSize = CGSize(width: floor(image.size.width * scale), height: floor(image.size.height * scale))

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    /// 居中裁成 4:3：横屏为 4:3，竖屏为 3:4，保证成片比例与取景框一致。
    static func cropToFourThree(_ image: UIImage) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let currentAspect = size.width / size.height
        let targetAspect: CGFloat = currentAspect > 1 ? 4.0 / 3.0 : 3.0 / 4.0
        guard abs(currentAspect - targetAspect) > 0.005 else { return image }

        let cropRect: CGRect
        if currentAspect > targetAspect {
            let width = size.height * targetAspect
            cropRect = CGRect(x: (size.width - width) / 2, y: 0, width: width, height: size.height)
        } else {
            let height = size.width / targetAspect
            cropRect = CGRect(x: 0, y: (size.height - height) / 2, width: size.width, height: height)
        }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: cropRect.size, format: format).image { _ in
            image.draw(in: CGRect(x: -cropRect.minX,
                                  y: -cropRect.minY,
                                  width: size.width,
                                  height: size.height))
        }
    }

    /// 按设置压缩并编码为 JPEG；关闭压缩时只做最高质量的 JPEG 编码，不缩放。
    static func encodeJPEG(_ image: UIImage, compress: Bool) -> Data? {
        let target = compress ? resize(image, maxDimension: Constants.compressMaxDimension) : image
        return target.jpegData(compressionQuality: compress ? Constants.jpegQuality : 1.0)
    }
}
