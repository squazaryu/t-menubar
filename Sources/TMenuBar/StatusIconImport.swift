import Foundation
import ImageIO
import UniformTypeIdentifiers

enum StatusIconImport {
    static let fileSizeLimit = 8 * 1024 * 1024
    static let dimensionLimit = 4096
    static let thumbnailSize = 128

    static func read(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= fileSizeLimit else {
            throw ImportError.tooLarge
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: fileSizeLimit + 1) ?? Data()
        return try normalizedImage(from: bytes)
    }

    static func normalizedImage(from data: Data) throws -> Data {
        guard data.count <= fileSizeLimit else { throw ImportError.tooLarge }
        let cacheOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, cacheOptions),
              let type = CGImageSourceGetType(source) as String?,
              [UTType.png.identifier, UTType.jpeg.identifier].contains(type),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, cacheOptions) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else {
            throw ImportError.unsupported
        }
        guard width <= dimensionLimit, height <= dimensionLimit else { throw ImportError.tooLarge }
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailSize
        ] as CFDictionary
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions),
              let image = withoutTransparentMargins(thumbnail) else {
            throw ImportError.unsupported
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            throw ImportError.unsupported
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination), output.length <= AppearanceSettings.storedImageLimit else {
            throw ImportError.unsupported
        }
        return output as Data
    }

    private static func withoutTransparentMargins(_ image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        let row = width * 4
        var pixels = [UInt8](repeating: 0, count: row * height)
        return pixels.withUnsafeMutableBytes { buffer in
            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: row,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo) else {
                return nil
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var minX = width, minY = height, maxX = -1, maxY = -1
            for y in 0..<height {
                for x in 0..<width where buffer[y * row + x * 4 + 3] >= 16 {
                    minX = min(minX, x)
                    minY = min(minY, y)
                    maxX = max(maxX, x)
                    maxY = max(maxY, y)
                }
            }
            guard maxX >= minX, maxY >= minY else { return nil }
            return context.makeImage()?.cropping(to: CGRect(x: minX, y: minY,
                                                            width: maxX - minX + 1, height: maxY - minY + 1))
        }
    }
}

private enum ImportError: LocalizedError {
    case tooLarge
    case unsupported

    var errorDescription: String? {
        switch self {
        case .tooLarge: "Выберите изображение до 8 МБ и не больше 4096 × 4096 пикселей."
        case .unsupported: "Не удалось открыть изображение. Выберите обычный PNG или JPEG."
        }
    }
}
