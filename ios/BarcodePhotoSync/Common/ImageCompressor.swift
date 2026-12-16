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

    /// 按设置压缩并编码为 JPEG
    static func encodeJPEG(_ image: UIImage, compress: Bool) -> Data? {
        let target = compress ? resize(image, maxDimension: Constants.compressMaxDimension) : image
        return target.jpegData(compressionQuality: compress ? Constants.jpegQuality : 0.95)
    }
}
