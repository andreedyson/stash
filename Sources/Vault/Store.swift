import Foundation
import SQLite3

public func webURL(_ text: String) -> URL? {
  guard !text.contains(where: \.isWhitespace), let u = URL(string: text),
    ["https", "http"].contains(u.scheme?.lowercased() ?? ""), u.host != nil
  else { return nil }
  return u
}

public func classify(_ text: String) -> String {
  if webURL(text) != nil { return "Links" }
  let s = text.lowercased()
  if s.range(
    of:
      #"\b(bca|bank\s+mandiri|livin|qris|gopay|ovo|shopeepay|transfer\s+(berhasil|ke|dana|bank)|receipt|struk|invoice|total\s+bayar|rp\.?\s?\d)"#,
    options: .regularExpression) != nil
  {
    return "Receipts"
  }
  if s.range(
    of:
      #"\b(func|function|const|import|class|let|var|def|return|async|struct|export)\s|=>|->|\);|</\w+>"#,
    options: .regularExpression) != nil
  {
    return "Code"
  }
  return "UI & Design"
}

public func tone(_ hex: String) -> String {
  let n = Int(hex.suffix(6), radix: 16) ?? 0
  let (r, g, b) = (n >> 16, n >> 8 & 255, n & 255)
  if g > r + 20 && g > b && g > 65 { return "emerald" }
  if r > b + 35 && r >= g && r > 100 { return "amber" }
  return 3 * r + 6 * g + b < 1460 ? "dark" : "paper"
}

public struct Item: Codable, Identifiable, Sendable {
  public var id = UUID().uuidString
  public var title: String
  public var text: String
  public var path: String?
  public var link: URL?
  public var date = Date()
  public var colors: [String] = []
  public var ratio = 1.5
  public var customBucket: String?
  public var bucket: String {
    if let customBucket, !customBucket.isEmpty { return customBucket }
    return link == nil
      ? classify(text + (path.map { " " + URL(fileURLWithPath: $0).lastPathComponent } ?? ""))
      : "Links"
  }
  public var shade: String { tone(colors.first ?? "F6F5F0") }
  public init(_ title: String, text: String = "", path: String? = nil, link: URL? = nil) {
    self.title = title
    self.text = text
    self.path = path
    self.link = link
  }
}

// Owned by the indexing actor. Keep one connection and bind all user input.
public final class Store {
  private var db: OpaquePointer?
  public init(_ path: String) throws {
    guard sqlite3_open(path, &db) == SQLITE_OK else { throw failure }
    try run("PRAGMA cache_size = -512")
    try run("PRAGMA mmap_size = 0")
    try run("PRAGMA temp_store = FILE")
    try run(
      "CREATE VIRTUAL TABLE IF NOT EXISTS vault USING fts5(id UNINDEXED, path UNINDEXED, bucket, shade UNINDEXED, content, payload UNINDEXED, stamp UNINDEXED)"
    )
  }
  deinit { sqlite3_close(db) }
  public func releaseMemory() {
    if let db { sqlite3_db_release_memory(db) }
  }
  private var failure: NSError {
    NSError(
      domain: "Stash", code: 1,
      userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
  }
  @discardableResult private func run(_ sql: String, _ args: [String] = []) throws -> [String] {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw failure }
    defer { sqlite3_finalize(stmt) }
    for (i, arg) in args.enumerated() {
      guard
        sqlite3_bind_text(
          stmt, Int32(i + 1), arg, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
          == SQLITE_OK
      else { throw failure }
    }
    var result = [String]()
    while true {
      switch sqlite3_step(stmt) {
      case SQLITE_DONE: return result
      case SQLITE_ROW: result.append(String(cString: sqlite3_column_text(stmt, 0)))
      default: throw failure
      }
    }
  }
  public func paths() throws -> Set<String> {
    Set(try run("SELECT path FROM vault WHERE path != ''"))
  }
  public func add(_ i: Item) throws {
    let body = [
      i.title, i.shade, i.colors.joined(separator: " "), i.text, i.link?.absoluteString ?? "",
      i.path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "",
    ].joined(separator: " ")
    try run(
      "INSERT INTO vault VALUES(?,?,?,?,?,?,?)",
      [
        i.id, i.path ?? "", i.bucket, i.shade, body,
        String(decoding: try JSONEncoder().encode(i), as: UTF8.self),
        String(i.date.timeIntervalSince1970),
      ])
  }
  public func search(_ query: String = "", bucket: String = "All", shade: String = "All") throws
    -> [Item]
  {
    var sql = "SELECT payload FROM vault WHERE 1"
    var args = [String]()
    let words = query.split { !$0.isLetter && !$0.isNumber }
    if !words.isEmpty {
      sql += " AND vault MATCH ?"
      args.append(words.map { "\"\($0)\"*" }.joined(separator: " "))
    }
    if bucket != "All" {
      sql += " AND bucket = ?"
      args.append(bucket)
    }
    if shade != "All" {
      sql += " AND shade = ?"
      args.append(shade)
    }
    return try run(sql + " ORDER BY CAST(stamp AS REAL) DESC, rowid DESC", args).map {
      try JSONDecoder().decode(Item.self, from: Data($0.utf8))
    }
  }
  public func delete(_ id: String) throws { try run("DELETE FROM vault WHERE id = ?", [id]) }
  public func setBucket(_ id: String, bucket: String) throws {
    guard let raw = try run("SELECT payload FROM vault WHERE id = ? LIMIT 1", [id]).first,
      var item = try? JSONDecoder().decode(Item.self, from: Data(raw.utf8))
    else { return }
    item.customBucket = bucket
    try delete(id)
    try add(item)
  }
  public func prune() throws -> [Item] {
    let missing = try search().filter {
      $0.path.map { !FileManager.default.fileExists(atPath: $0) } ?? false
    }
    for i in missing { try delete(i.id) }
    return missing
  }
}
