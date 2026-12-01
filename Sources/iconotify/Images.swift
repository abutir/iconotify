import AppKit
import CryptoKit
import Foundation

enum Images {
    private static let _masterSide = 1024

    private static let _downloadTimeoutMs = 30_000

    // Copies the image under its content hash so moving or deleting the original is safe.
    static func importImage(from source: String) throws -> URL {
        let data: Data
        if source.lowercased().hasPrefix("http://") || source.lowercased().hasPrefix("https://") {
            data = try download(source)
        } else {
            let file = URL(fileURLWithPath: Paths.normalize(source))
            guard FileManager.default.fileExists(atPath: file.path) else {
                throw CliError("no such file: \(file.path)")
            }
            data = try Data(contentsOf: file)
        }
        guard let ext = imageExtension(of: data) else {
            throw CliError("only PNG and JPG images are supported: \(source)")
        }
        guard NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil) != nil else {
            throw CliError("not a readable image: \(source)")
        }
        return try store(data, ext: ext)
    }

    private static func store(_ data: Data, ext: String) throws -> URL {
        try FileManager.default.createDirectory(at: Paths.imagesDir, withIntermediateDirectories: true)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let destination = Paths.imagesDir.appendingPathComponent("\(hash).\(ext)")
        if !FileManager.default.fileExists(atPath: destination.path) {
            try data.write(to: destination, options: .atomic)
        }
        return destination
    }

    // The extension comes from the decoded bytes, so a URL without a file name still works.
    private static func imageExtension(of data: Data) -> String? {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            return "png"
        }
        if data.starts(with: [0xFF, 0xD8, 0xFF]) {
            return "jpg"
        }
        return nil
    }

    private static func download(_ address: String) throws -> Data {
        guard let url = URL(string: address) else {
            throw CliError("invalid URL: \(address)")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = Double(_downloadTimeoutMs) / 1000
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<Data, Error> = .failure(CliError("download failed: \(address)"))
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            defer {
                semaphore.signal()
            }
            if let error {
                result = .failure(CliError("Download failed: \(error.localizedDescription)"))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status), let data else {
                result = .failure(CliError("Download failed (\(status))"))
                return
            }
            let mimeType = response?.mimeType ?? ""
            guard mimeType.hasPrefix("image/") || imageExtension(of: data) != nil else {
                result = .failure(CliError("Not an image (\(mimeType))"))
                return
            }
            result = .success(data)
        }
        task.resume()
        if semaphore.wait(timeout: .now() + .milliseconds(_downloadTimeoutMs)) == .timedOut {
            task.cancel()
            throw CliError("download timed out after \(_downloadTimeoutMs) ms: \(address)")
        }
        return try result.get()
    }

    static func builtinImage() throws -> URL {
        guard let data = embeddedSection("__iconotify_icon") else {
            throw CliError("the built-in icon is missing from this binary")
        }
        return try store(data, ext: "jpg")
    }

    // Aspect-fits the image into a transparent square so non-square images are padded, not stretched.
    static func writeSquareMaster(from image: URL, to destination: URL) throws {
        guard let cgImage = NSImage(contentsOf: image)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw CliError("not a readable image: \(image.path)")
        }
        let side = CGFloat(_masterSide)
        let scale = side / CGFloat(max(cgImage.width, cgImage.height))
        let width = CGFloat(cgImage.width) * scale
        let height = CGFloat(cgImage.height) * scale
        let (rep, context) = try makeCanvas()
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height))
        try writePng(rep, to: destination)
    }

    private static func makeCanvas() throws -> (NSBitmapImageRep, CGContext) {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: _masterSide, pixelsHigh: _masterSide, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else {
            throw CliError("cannot create an image canvas")
        }
        return (rep, context)
    }

    private static func writePng(_ rep: NSBitmapImageRep, to destination: URL) throws {
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw CliError("cannot encode PNG")
        }
        try data.write(to: destination, options: .atomic)
    }
}
