import SwiftUI
import UIKit

struct MoonDisk: View, Equatable {
    let reading: MoonReading

    var body: some View {
        if let image = LunarTexture.bundled?.render(reading) {
            Image(decorative: image, scale: 1)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .accessibilityHidden(true)
        } else {
            ContentUnavailableView("Moon image unavailable", systemImage: "moon",
                                   description: Text("Phase and direction readings are available below."))
        }
    }
}

private struct LunarTexture {
    static let bundled = Bundle.main.url(forResource: "lunar-albedo", withExtension: "jpg")
        .flatMap { UIImage(contentsOfFile: $0.path)?.cgImage }
        .flatMap(LunarTexture.init)

    private static let size = 320
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

    let width: Int
    let height: Int
    let pixels: [UInt8]

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let loaded = buffer.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height,
                                          bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: Self.colorSpace, bitmapInfo: Self.bitmapInfo.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard loaded else { return nil }
        pixels = buffer
    }

    func render(_ reading: MoonReading) -> CGImage? {
        let size = Self.size
        let radius = Double(size) / 2 - 1
        let light = DiskLight(fraction: reading.fraction, rotation: reading.rotation)
        let roll = reading.surfaceRotation * Astronomy.radians
        let cosine = cos(roll)
        let sine = sin(roll)
        var output = [UInt8](repeating: 0, count: size * size * 4)
        for row in 0..<size {
            let y = (Double(row) + 0.5 - Double(size) / 2) / radius
            for column in 0..<size {
                let x = (Double(column) + 0.5 - Double(size) / 2) / radius
                let squared = x * x + y * y
                guard squared < 1 else { continue }
                let z = sqrt(1 - squared)
                let alpha = min(1, (1 - sqrt(squared)) * radius)
                let index = (row * size + column) * 4
                output[index + 3] = UInt8(255 * alpha)
                let incidence = light.x * x + light.y * y + light.z * z
                guard incidence > 0 else { continue }
                // The bitmap's y axis points down while the lunar texture's north points up.
                let east = cosine * x + sine * y
                let north = sine * x - cosine * y
                let u = 0.5 + atan2(east, z) / (2 * .pi)
                let v = 0.5 - asin(min(1, max(-1, north))) / .pi
                let source = (min(height - 1, Int(v * Double(height))) * width + Int(u * Double(width))) * 4
                let reflected = 0.85 * 2 * incidence / max(0.015, incidence + z) + 0.15 * incidence
                let brightness = pow(min(1, reflected), 1 / 2.2) * alpha
                for channel in 0..<3 {
                    output[index + channel] = UInt8(Double(pixels[source + channel]) * brightness)
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(output) as CFData) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: size * 4, space: Self.colorSpace, bitmapInfo: Self.bitmapInfo,
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
