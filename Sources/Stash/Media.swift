import AppKit
import ImageIO
import Vault

let root = URL.applicationSupportDirectory.appendingPathComponent("Stash")
let thumbs = root.appendingPathComponent("thumbnails")
let clips = root.appendingPathComponent("clips")
func thumb(_ id: String) -> URL { thumbs.appendingPathComponent(id + ".jpg") }
func supported(_ u: URL) -> Bool {
  ["png", "jpeg", "jpg", "heic", "webp"].contains(u.pathExtension.lowercased())
}

func downsampledCGImage(at url: URL, maxPixelSize: Int) -> CGImage? {
  let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
  guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
  let thumbOptions =
    [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceShouldCache: false,
    ] as CFDictionary
  return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions)
}

func downsampledImage(at url: URL, maxPixelSize: Int) -> NSImage? {
  guard let cg = downsampledCGImage(at: url, maxPixelSize: maxPixelSize) else { return nil }
  return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
}

func previewCG(_ path: String) -> CGImage? {
  downsampledCGImage(at: URL(fileURLWithPath: path), maxPixelSize: 720)
}

// Vision & CoreImage live in a separate StashWorker binary so the main UI process never links them
// and all model/bitmap memory is reclaimed immediately when each worker exits.
actor Processor {
  private func workerURL() -> URL? {
    if let exe = Bundle.main.executableURL {
      let sibling = exe.deletingLastPathComponent().appendingPathComponent("StashWorker")
      if FileManager.default.isExecutableFile(atPath: sibling.path) { return sibling }
    }
    return nil
  }

  func process(_ file: URL?, data: Data?) throws -> Item {
    guard let worker = workerURL() else { throw CocoaError(.fileNoSuchFile) }
    let process = Process()
    process.executableURL = worker
    process.arguments = file.map { [$0.path] } ?? []
    let input = Pipe()
    let output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    try process.run()
    if let data { try input.fileHandleForWriting.write(contentsOf: data) }
    try input.fileHandleForWriting.close()
    let result = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    return try JSONDecoder().decode(Item.self, from: result)
  }
}

actor Index {
  private var store: Store?
  func db() throws -> Store {
    if let store { return store }
    for dir in [thumbs, clips] {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    let s = try Store(root.appendingPathComponent("vault.sqlite").path)
    store = s
    return s
  }
  func query(_ q: String, _ b: String, _ t: String) throws -> [Item] {
    try db().search(q, bucket: b, shade: t)
  }
  func save(_ item: Item) throws { try db().add(item) }
  func setBucket(_ id: String, _ bucket: String) throws { try db().setBucket(id, bucket: bucket) }
  func paths() throws -> Set<String> { try db().paths() }
  func releaseMemory() { store?.releaseMemory() }
  func remove(_ item: Item?) throws {
    let removed: [Item]
    if let item {
      try db().delete(item.id)
      removed = [item]
    } else {
      removed = try db().prune()
    }
    for i in removed {
      try? FileManager.default.removeItem(at: thumb(i.id))
      if i.path == clips.appendingPathComponent(i.id + ".jpg").path {
        try? FileManager.default.removeItem(atPath: i.path!)
      }
    }
  }
  func files(_ folder: URL) throws -> [URL] {
    let urls = try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
      options: .skipsHiddenFiles)
    return urls.filter(supported).map {
      (
        $0,
        (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
          ?? .distantPast
      )
    }.sorted { $0.1 > $1.1 }.map(\.0)
  }
  func stats() -> String {
    func size(_ u: URL) -> Int64 {
      Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
    func total(_ dir: URL) -> Int64 {
      ((try? FileManager.default.contentsOfDirectory(
        at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []).reduce(0) { $0 + size($1) }
    }
    return String(
      format: "DB %.3f MB   ·   Thumbnails %.3f MB   ·   Clips %.3f MB",
      Double(size(root.appendingPathComponent("vault.sqlite"))) / 1e6, Double(total(thumbs)) / 1e6,
      Double(total(clips)) / 1e6)
  }
}

func pageTitle(_ url: URL) async -> String? {
  var req = URLRequest(url: url, timeoutInterval: 5)
  req.setValue("bytes=0-65535", forHTTPHeaderField: "Range")
  let session = URLSession(configuration: .ephemeral)
  defer { session.invalidateAndCancel() }
  guard let (bytes, response) = try? await session.bytes(for: req), response.mimeType == "text/html"
  else { return nil }
  var data = Data()
  do {
    for try await byte in bytes {
      data.append(byte)
      if data.count >= 65536 { break }
    }
  } catch { return nil }
  let html = String(decoding: data, as: UTF8.self)
  guard let match = html.range(of: "(?is)<title[^>]*>.*?</title>", options: .regularExpression)
  else { return nil }
  return html[match].replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
    .replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
}
