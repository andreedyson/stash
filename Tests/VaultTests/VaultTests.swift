import Foundation
import Testing
import Vault

@Test func buckets() {
  for sample in ["BCA", "Bank Mandiri", "QRIS", "GoPay", "Rp100.000", "transfer berhasil", "Receipt"]
  {
    #expect(classify(sample) == "Receipts")
  }
  #expect(classify("Belajar Mandiri Online") == "UI & Design")
  #expect(classify("const app = new Hono()") == "Code")
  #expect(classify("https://example.com/receipt") == "Links")
  #expect(classify("Typography") == "UI & Design")
}
@Test func tones() {
  #expect(tone("#18181B") == "dark")
  #expect(tone("#F6F5F0") == "paper")
  #expect(tone("#FB923C") == "amber")
  #expect(tone("#34D399") == "emerald")
}
@Test func searchAndFilter() throws {
  let s = try Store(":memory:")
  var i = Item("Example", text: "BCA monthly quota", path: "/tmp/billing.png")
  i.colors = ["#18181b"]
  try s.add(i)
  try s.add(Item("Link", link: URL(string: "https://example.com")))
  let rows = try s.search("bca quo", bucket: "Receipts", shade: "dark")
  #expect(rows.map(\.id) == [i.id])
  #expect(try s.search("quota", shade: "paper").isEmpty)
  #expect(try s.search("quota", bucket: "Code").isEmpty)
  #expect(try s.search("billing").count == 1)
  #expect(try s.search("receip").count == 1)
  #expect(try s.search("example.com").count == 1)
  try s.delete(i.id)
  #expect(try s.search("bca").isEmpty)
}
@Test func prune() throws {
  let s = try Store(":memory:")
  try s.add(Item("missing", path: "/tmp/" + UUID().uuidString))
  try s.add(Item("kept", path: #filePath))
  try s.add(Item("text"))
  #expect(try s.prune().count == 1)
  #expect(try s.search().count == 2)
}

@Test func durableIndex() throws {
  let file = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  do {
    let s = try Store(file.path)
    let item = Item("Designer's guide", text: "O'Brien’s layout")
    try s.add(item)
  }
  let reopened = try Store(file.path)
  #expect(try reopened.search("O'Brien").count == 1)
  #expect(try reopened.search("design").count == 1)
  #expect(try reopened.search("x' OR 1=1 --").isEmpty)
}

@Test func bucketOverride() throws {
  let s = try Store(":memory:")
  let item = Item("Design Shot", text: "Typography hero", path: "/tmp/shot.png")
  try s.add(item)
  #expect(try s.search("", bucket: "UI & Design").count == 1)
  try s.setBucket(item.id, bucket: "Code")
  #expect(try s.search("", bucket: "UI & Design").isEmpty)
  #expect(try s.search("", bucket: "Code").map(\.id) == [item.id])
}
