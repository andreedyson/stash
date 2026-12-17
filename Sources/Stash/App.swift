@preconcurrency import AppKit
import Carbon
import QuickLookUI
import SwiftUI
import Vault

@main @MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate,
  QLPreviewPanelDataSource, ObservableObject
{
  static let shared = App()
  static func main() {
    let app = NSApplication.shared
    app.delegate = shared
    app.setActivationPolicy(.accessory)
    app.run()
  }
  let index = Index()
  let processor = Processor()
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680),
    styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
    backing: .buffered, defer: true)
  lazy var status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  @Published var items = [Item]()
  @Published var selected: String?
  @Published var query = "" { didSet { refresh() } }
  @Published var bucket = "All" { didSet { refresh() } }
  @Published var shade = "All" { didSet { refresh() } }
  @Published var focus = 0
  @Published var settings = false
  @Published var message = ""
  @Published var toastText: String?
  @Published var busy = 0
  @Published var stats = ""
  var columns = 3
  var previewURL: URL?
  var toastTask: Task<Void, Never>?
  var current: Item? { items.first { $0.id == selected } }
  let folder = URL(
    fileURLWithPath: ((UserDefaults.standard.persistentDomain(forName: "com.apple.screencapture")?[
      "location"] as? String ?? "~/Desktop") as NSString).expandingTildeInPath)
  var downloads: Bool { UserDefaults.standard.bool(forKey: "downloads") }
  var folders: Set<URL> { downloads ? [folder, .downloadsDirectory] : [folder] }
  var watchers = [DispatchSourceFileSystemObject]()
  var pending = Set<String>()
  var ignored = Set(UserDefaults.standard.stringArray(forKey: "removed") ?? []) {
    didSet { UserDefaults.standard.set(Array(ignored), forKey: "removed") }
  }
  var known = Set<String>()
  var seen = [URL: Set<URL>]()
  var debounce: Task<Void, Never>?
  var searchTask: Task<Void, Never>?
  var keys = [EventHotKeyRef]()
  var shortcut = "⌘⇧Space"

  func applicationDidFinishLaunching(_ notification: Notification) {
    window.title = "Stash"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isReleasedWhenClosed = false
    window.isMovableByWindowBackground = true
    window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    window.delegate = self
    window.center()
    let menu = NSMenu()
    let edit = NSMenu()
    let entry = NSMenuItem()
    menu.addItem(entry)
    entry.submenu = edit
    for (title, key, action) in [
      ("Cut", "x", "cut:"), ("Copy", "c", "copy:"), ("Paste", "v", "paste:"),
      ("Select All", "a", "selectAll:"),
    ] {
      edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
    }
    NSApp.mainMenu = menu
    registerKeys()
    let icon = Bundle.main.url(forResource: "Tray", withExtension: "png").flatMap {
      NSImage(contentsOf: $0)
    }
    icon?.size = NSSize(width: 18, height: 18)
    icon?.isTemplate = true
    status.button?.image = icon
    let tray = NSMenu()
    for (title, action) in [
      ("Show Stash   " + shortcut, #selector(show)), ("Clip Clipboard   ⌘⇧S", #selector(clip)),
      ("Settings…", #selector(preferences)), ("Quit Stash", #selector(quit)),
    ] {
      let entry = tray.addItem(withTitle: title, action: action, keyEquivalent: "")
      entry.target = self
    }
    status.menu = tray
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      MainActor.assumeIsolated { App.shared.handle(event) } ? nil : event
    }
    show()
    Task {
      do {
        known = try await index.paths()
        refresh()
        watch()
        await scan(initial: true)
      } catch { fail(error) }
    }
  }
  func registerKeys() {
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        var key = EventHotKeyID()
        GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &key)
        let id = key.id
        Task { @MainActor in
          if id == 1 { App.shared.toggle() } else { App.shared.clip() }
        }
        return noErr
      }, 1, &spec, nil, nil)
    func bind(_ code: Int, _ modifier: Int, _ id: UInt32) -> Bool {
      var ref: EventHotKeyRef?
      let result = RegisterEventHotKey(
        UInt32(code), UInt32(modifier | shiftKey), EventHotKeyID(signature: 0x5354_5348, id: id),
        GetApplicationEventTarget(), 0, &ref)
      if let ref { keys.append(ref) }
      return result == noErr
    }
    if !bind(kVK_Space, cmdKey, 1) {
      shortcut = bind(kVK_ANSI_V, optionKey, 1) ? "⌥⇧V" : ""
    }
    if !bind(kVK_ANSI_S, cmdKey, 2) { message = "⌘⇧S unavailable. Use Clip Clipboard in the menu." }
  }
  func toggle() { if window.isVisible { hide() } else { show() } }
  func hide() {
    searchTask?.cancel()
    if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(),
      panel.isVisible
    {
      panel.orderOut(nil)
    }
    window.orderOut(nil)
    selected = nil
    settings = false
    items = []
    clearImageCaches()
    window.contentView = NSView()
    Task { await index.releaseMemory() }
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    hide()
    return false
  }
  @objc func show() {
    if !(window.contentView is NSHostingView<VaultView>) {
      window.contentView = NSHostingView(rootView: VaultView(app: self))
    }
    NSApp.activate(ignoringOtherApps: true)
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
    refresh()
    focus += 1
  }
  func toast(_ text: String) {
    toastTask?.cancel()
    toastText = text
    toastTask = Task {
      try? await Task.sleep(for: .milliseconds(1600))
      if !Task.isCancelled { toastText = nil }
    }
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func preferences() {
    show()
    settings = true
  }
  func fail(_ error: Error) {
    NSLog("%@", String(describing: error))
    message = error.localizedDescription
  }
  func refresh() {
    guard window.isVisible else { return }
    searchTask?.cancel()
    searchTask = Task {
      do {
        if Task.isCancelled { return }
        let rows = try await index.query(query, bucket, shade)
        if Task.isCancelled { return }
        items = rows
        if current == nil { selected = nil }
        if settings { stats = await index.stats() }
      } catch { fail(error) }
    }
  }
  func watch() {
    watchers.forEach { $0.cancel() }
    watchers.removeAll()
    for dir in folders {
      let fd = open(dir.path, O_EVTONLY)
      guard fd >= 0 else {
        message = "Cannot watch " + dir.path
        continue
      }
      let source = DispatchSource.makeFileSystemObjectSource(
        fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
      source.setCancelHandler { close(fd) }
      source.setEventHandler { [weak self] in
        guard let self else { return }
        self.debounce?.cancel()
        self.debounce = Task {
          try? await Task.sleep(for: .milliseconds(650))
          if !Task.isCancelled { await self.scan() }
        }
      }
      source.resume()
      watchers.append(source)
    }
  }
  func scan(initial: Bool = false, all: Bool = false) async {
    for dir in folders {
      do {
        let files = try await index.files(dir)
        let previous = seen[dir] ?? []
        seen[dir] = Set(files)
        let batch =
          all ? files : initial ? Array(files.prefix(30)) : files.filter { !previous.contains($0) }
        for u in batch where !known.contains(u.path) && !ignored.contains(u.path) {
          capture(u, silent: true)
        }
      } catch { fail(error) }
    }
  }
  func pulse() {
    status.button?.contentTintColor = .systemGreen
    Task {
      try? await Task.sleep(for: .milliseconds(650))
      status.button?.contentTintColor = nil
    }
  }
  func capture(_ url: URL? = nil, data: Data? = nil, silent: Bool = false) {
    if let url {
      guard supported(url) else {
        message = "Unsupported image"
        return
      }
      guard !known.contains(url.path), pending.insert(url.path).inserted else {
        if !silent { pulse() }
        return
      }
    }
    busy += 1
    Task {
      defer {
        busy -= 1
        if let url { pending.remove(url.path) }
      }
      do {
        let item = try await processor.process(url, data: data)
        try await index.save(item)
        if let path = item.path {
          known.insert(path)
          if ignored.contains(path) { ignored.remove(path) }
        }
        refresh()
        if !silent {
          pulse()
          toast("Saved to Stash")
        }
      } catch { fail(error) }
    }
  }
  func stash(_ string: String) {
    let s = string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !s.isEmpty else { return }
    Task {
      let url = webURL(s)
      var item = Item(String(s.prefix(75)), text: s, link: url)
      if let url { item.title = await pageTitle(url) ?? url.host ?? s }
      do {
        try await index.save(item)
        refresh()
        pulse()
        toast(url == nil ? "Clipped text" : "Saved link")
      } catch { fail(error) }
    }
  }
  @objc func clip() {
    let board = NSPasteboard.general
    if let path = board.string(forType: .fileURL), let file = URL(string: path), file.isFileURL {
      capture(file)
    } else if let s = board.string(forType: .URL) {
      stash(s)
    } else if let data = board.data(forType: .png) ?? board.data(forType: .tiff) {
      capture(data: data)
    } else if let s = board.string(forType: .string) {
      stash(s)
    } else {
      message = "Clipboard contains no image, URL or text"
    }
  }
  func remove(_ item: Item?) {
    Task {
      do {
        try await index.remove(item)
        if let path = item?.path, !path.hasPrefix(clips.path + "/") { ignored.insert(path) }
        known = try await index.paths()
        refresh()
        toast(item == nil ? "Pruned missing files" : "Removed from Stash")
      } catch { fail(error) }
    }
  }
  func setBucket(_ item: Item, _ newBucket: String) {
    Task {
      do {
        try await index.setBucket(item.id, newBucket)
        refresh()
        toast("Moved to " + newBucket)
      } catch { fail(error) }
    }
  }
  func copyString(_ value: String, label: String) {
    let board = NSPasteboard.general
    board.clearContents()
    board.setString(value, forType: .string)
    toast(label)
  }
  func copy(_ i: Item, text: Bool = false) {
    autoreleasepool {
      let board = NSPasteboard.general
      if !text, let path = i.path, let image = NSImage(contentsOfFile: path) {
        board.clearContents()
        board.writeObjects([image])
        toast("Copied image")
      } else {
        board.clearContents()
        board.setString(i.text, forType: .string)
        toast(i.path == nil ? "Copied text" : "Copied OCR text")
      }
    }
  }
  func openItem(_ i: Item) {
    if let link = i.link {
      NSWorkspace.shared.open(link)
    } else if let path = i.path {
      let url = URL(fileURLWithPath: path)
      guard FileManager.default.fileExists(atPath: path) else {
        toast("Original file missing")
        return
      }
      previewURL = url
      if let panel = QLPreviewPanel.shared() {
        if panel.isVisible {
          panel.orderOut(nil)
        } else {
          panel.dataSource = self
          panel.reloadData()
          panel.makeKeyAndOrderFront(nil)
        }
      } else {
        NSWorkspace.shared.open(url)
      }
    }
  }
  nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
    MainActor.assumeIsolated { previewURL == nil ? 0 : 1 }
  }
  nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int)
    -> (any QLPreviewItem)!
  {
    MainActor.assumeIsolated { previewURL as NSURL? }
  }
  func handle(_ e: NSEvent) -> Bool {
    guard window.isKeyWindow, !settings else { return false }
    let flags = e.modifierFlags.intersection([.command, .shift, .option, .control])
    if flags == .command && e.keyCode == 40 {
      focus += 1
      return true
    }
    if flags == .command && e.keyCode == 12 {
      quit()
      return true
    }
    if flags == .command && e.keyCode == 13 {
      hide()
      return true
    }
    if e.keyCode == 53 {
      if selected != nil { selected = nil } else { hide() }
      return true
    }
    if e.keyCode == 36 && current == nil, let first = items.first {
      selected = first.id
      return true
    }
    if let i = current {
      if e.keyCode == 36 || (e.keyCode == 49 && !(window.firstResponder is NSTextView)) {
        openItem(i)
        return true
      }
      if e.keyCode == 8 && flags == [.command, .shift] {
        copy(i, text: true)
        return true
      }
      if e.keyCode == 8 && flags == .command {
        if let editor = window.firstResponder as? NSTextView, editor.selectedRange().length > 0 {
          return false
        }
        copy(i)
        return true
      }
    }
    guard flags.isEmpty, !items.isEmpty, (123...126).contains(e.keyCode) else { return false }
    if selected == nil && e.keyCode < 125 && !query.isEmpty { return false }
    let step = [-1, 1, columns, -columns][Int(e.keyCode) - 123]
    let pos = items.firstIndex { $0.id == selected }.map { $0 + step } ?? 0
    selected = items[min(max(0, pos), items.count - 1)].id
    window.makeFirstResponder(nil)
    return true
  }
}
