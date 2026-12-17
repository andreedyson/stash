import AppKit
import CoreImage
import Foundation
import ImageIO
import Vault
import Vision

private let root = URL.applicationSupportDirectory.appendingPathComponent("Stash")
private let thumbs = root.appendingPathComponent("thumbnails")
private let clips = root.appendingPathComponent("clips")
private func thumb(_ id: String) -> URL { thumbs.appendingPathComponent(id + ".jpg") }

private func scaled(_ source: CGImageSource, _ size: Int) -> CGImage? {
  CGImageSourceCreateThumbnailAtIndex(
    source, 0,
    [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: size,
      kCGImageSourceShouldCache: false,
    ] as CFDictionary)
}

private func jpeg(_ image: CGImage, _ url: URL, _ limit: Int) throws {
  let rep = NSBitmapImageRep(cgImage: image)
  for quality in [0.84, 0.65, 0.45, 0.28, 0.15] {
    if let data = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]),
      data.count <= limit || quality == 0.15
    {
      try data.write(to: url, options: .atomic)
      return
    }
  }
  throw CocoaError(.fileWriteUnknown)
}

private struct ImageWorker {
  private let context = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])

  private func palette(_ cg: CGImage) -> [String] {
    let size = 64
    let image = CIImage(cgImage: cg).transformed(
      by: CGAffineTransform(
        scaleX: CGFloat(size) / CGFloat(cg.width), y: CGFloat(size) / CGFloat(cg.height)))
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    context.render(
      image, toBitmap: &pixels, rowBytes: size * 4,
      bounds: CGRect(x: 0, y: 0, width: size, height: size),
      format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())

    struct Bucket {
      var count = 0
      var r = 0
      var g = 0
      var b = 0
      var avgR: Int { r / max(1, count) }
      var avgG: Int { g / max(1, count) }
      var avgB: Int { b / max(1, count) }
      var saturation: Double {
        let rf = Double(avgR) / 255
        let gf = Double(avgG) / 255
        let bf = Double(avgB) / 255
        let hi = max(rf, gf, bf)
        let lo = min(rf, gf, bf)
        return hi > 0 ? (hi - lo) / hi : 0
      }
      var score: Double {
        // Boost saturated accents so brand/UI colors aren't drowned out by white/gray backgrounds
        Double(count) * (1.0 + saturation * saturation * 9.0)
      }
      var hex: String { String(format: "#%02X%02X%02X", avgR, avgG, avgB) }
    }

    var buckets = [Int: Bucket]()
    for p in stride(from: 0, to: pixels.count, by: 4) {
      let (r, g, b) = (Int(pixels[p]), Int(pixels[p + 1]), Int(pixels[p + 2]))
      let key = (r >> 4) * 256 + (g >> 4) * 16 + (b >> 4)
      var entry = buckets[key] ?? Bucket()
      entry.count += 1
      entry.r += r
      entry.g += g
      entry.b += b
      buckets[key] = entry
    }

    let minPixels = max(6, (size * size) / 400)
    let candidates = buckets.values.filter { $0.count >= minPixels }
    guard let dominant = candidates.max(by: { $0.count < $1.count }) else { return [] }

    func distinct(_ a: Bucket, _ b: Bucket) -> Bool {
      let dr = a.avgR - b.avgR
      let dg = a.avgG - b.avgG
      let db = a.avgB - b.avgB
      return (dr * dr + dg * dg + db * db) >= 48 * 48
    }

    var picked = [dominant]
    for candidate in candidates.sorted(by: { $0.score > $1.score }) {
      if picked.count >= 5 { break }
      if picked.allSatisfy({ distinct($0, candidate) }) {
        picked.append(candidate)
      }
    }
    return picked.map(\.hex)
  }

  func process(_ file: URL?, data: Data?) throws -> Item {
    try autoreleasepool {
      let options = [kCGImageSourceShouldCache: false] as CFDictionary
      let source =
        file.flatMap { CGImageSourceCreateWithURL($0 as CFURL, options) }
        ?? data.flatMap { CGImageSourceCreateWithData($0 as CFData, options) }
      guard let source, let image = scaled(source, 2200), let small = scaled(source, 520) else {
        throw CocoaError(.fileReadCorruptFile)
      }
      var item = Item(file?.lastPathComponent ?? "Clipboard", path: file?.path)
      item.ratio = Double(image.width) / Double(image.height)
      item.colors = palette(small)
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      try VNImageRequestHandler(cgImage: image).perform([request])
      item.text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(
        separator: "\n")
      if let file {
        item.date =
          (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
          ?? Date()
      } else {
        let target = clips.appendingPathComponent(item.id + ".jpg")
        try jpeg(image, target, 250_000)
        item.path = target.path
        item.title = String(item.text.prefix(55))
        if item.title.isEmpty { item.title = "Clipboard" }
      }
      try jpeg(small, thumb(item.id), 40_000)
      return item
    }
  }
}

do {
  let file = CommandLine.arguments.dropFirst(1).first.map { URL(fileURLWithPath: $0) }
  let data = file == nil ? FileHandle.standardInput.readDataToEndOfFile() : nil
  let item = try ImageWorker().process(file, data: data)
  try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(item))
} catch {
  exit(1)
}
