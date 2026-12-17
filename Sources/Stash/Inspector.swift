import ServiceManagement
import SwiftUI
import Vault

private struct ActionRow: View {
  let name: String
  let symbol: String
  let key: String
  let destructive: Bool
  let p: Palette
  let run: () -> Void
  @ViewState private var hover = false

  var body: some View {
    Button(action: run) {
      HStack(spacing: 9) {
        Image(systemName: symbol)
          .font(.system(size: 12))
          .frame(width: 16)
          .foregroundStyle(destructive ? (hover ? Color.red : p.muted) : (hover ? p.ink : p.muted))
        Text(name)
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(destructive ? (hover ? Color.red : p.muted) : p.ink)
        Spacer()
        if !key.isEmpty {
          Text(key)
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(p.muted)
        }
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 6)
      .background(
        hover ? (destructive ? Color.red.opacity(0.1) : p.ink.opacity(0.06)) : .clear,
        in: RoundedRectangle(cornerRadius: 6)
      )
      .contentShape(Rectangle())
    }
    .onHover { hover = $0 }
  }
}

private struct SwatchPill: View {
  let hex: String
  let p: Palette
  let action: () -> Void
  @ViewState private var hover = false
  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        Circle()
          .fill(Color(hex: hex))
          .overlay(Circle().strokeBorder(p.ink.opacity(0.24), lineWidth: 1))
          .frame(width: 11, height: 11)
        Text(hex)
          .font(.system(size: 10, design: .monospaced))
          .foregroundStyle(hover ? p.ink : p.muted)
      }
      .padding(.horizontal, 6)
      .padding(.vertical, 4)
      .background(hover ? p.ink.opacity(0.07) : p.bg.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
      .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(p.line, lineWidth: 1))
    }
    .help("Copy \(hex)")
    .onHover { hover = $0 }
  }
}

struct Inspector: View {
  @ObservedObject var app: App
  let item: Item
  let p: Palette
  @ViewState private var previewImage: NSImage?
  @ViewState private var closeHover = false

  var pin: URL? {
    let home = URL.homeDirectory.path
    return [
      "/Applications/PinSnap.app", home + "/Developer/pinsnap/build/bin/PinSnap.app",
      home + "/Developer/pinsnap/PinSnap.app", home + "/Developer/pinsnap/build/PinSnap.app",
    ].first { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
  }

  private var sourceLabel: String {
    if let host = item.link?.host { return host }
    if let path = item.path {
      let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
      let home = URL.homeDirectory.path
      return dir.hasPrefix(home) ? "~" + dir.dropFirst(home.count) : dir
    }
    return "Clipboard"
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        // Header: Re-categorizable bucket menu + close button
        HStack {
          Menu {
            ForEach(["UI & Design", "Receipts", "Links", "Code"], id: \.self) { b in
              Button {
                app.setBucket(item, b)
              } label: {
                if item.bucket == b {
                  Label(b, systemImage: "checkmark")
                } else {
                  Text(b)
                }
              }
            }
          } label: {
            Text(item.bucket).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
          }
          .menuStyle(.borderlessButton)
          .fixedSize()
          .help("Change category")

          Spacer()

          Button {
            app.selected = nil
          } label: {
            Image(systemName: "xmark")
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(closeHover ? p.ink : p.muted)
              .frame(width: 24, height: 24)
              .background(closeHover ? p.ink.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
          }
          .help("Close Inspector (Esc)")
          .onHover { closeHover = $0 }
        }

        // Preview image
        if item.path != nil, let image = previewImage {
          Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.ink.opacity(0.09), lineWidth: 1))
            .onTapGesture { app.openItem(item) }
            .help("Click to Quick Look (Space / ↵)")
        }

        // Title + concise source & date
        VStack(alignment: .leading, spacing: 5) {
          Text(item.title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(p.ink)
            .lineLimit(2)
            .textSelection(.enabled)
          HStack(spacing: 5) {
            Text(sourceLabel)
              .lineLimit(1)
              .truncationMode(.middle)
            Text("·")
            Text(item.date.formatted(date: .abbreviated, time: .shortened))
              .lineLimit(1)
          }
          .font(.system(size: 11))
          .foregroundStyle(p.muted)
        }

        // 1-click copy hex color swatches
        if !item.colors.isEmpty {
          LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 76), spacing: 6, alignment: .leading)],
            alignment: .leading, spacing: 6
          ) {
            ForEach(item.colors, id: \.self) { c in
              SwatchPill(hex: c, p: p) {
                app.copyString(c, label: "Copied \(c)")
              }
            }
          }
        }

        p.line.frame(height: 1)

        // Actions
        VStack(alignment: .leading, spacing: 2) {
          if !item.text.isEmpty {
            ActionRow(
              name: item.path == nil ? "Copy Text" : "Copy OCR Text", symbol: "doc.on.doc",
              key: "⌘⇧C", destructive: false, p: p
            ) {
              app.copy(item, text: true)
            }
          }
          if item.link != nil {
            ActionRow(
              name: "Open URL", symbol: "arrow.up.right", key: "↵", destructive: false, p: p
            ) {
              app.openItem(item)
            }
          }
          if let path = item.path {
            let u = URL(fileURLWithPath: path)
            ActionRow(name: "Copy Image", symbol: "photo", key: "⌘C", destructive: false, p: p) {
              app.copy(item)
            }
            ActionRow(
              name: "Quick Look", symbol: "eye", key: "Space", destructive: false, p: p
            ) {
              app.openItem(item)
            }
            if let pin {
              ActionRow(name: "Open in PinSnap", symbol: "pin", key: "", destructive: false, p: p) {
                NSWorkspace.shared.open([u], withApplicationAt: pin, configuration: .init()) {
                  _, error in
                  if error != nil { NSWorkspace.shared.open(u) }
                }
              }
            }
            ActionRow(
              name: "Reveal in Finder", symbol: "folder", key: "", destructive: false, p: p
            ) {
              NSWorkspace.shared.activateFileViewerSelecting([u])
            }
          }
          ActionRow(
            name: "Delete from Stash", symbol: "trash", key: "", destructive: true, p: p
          ) {
            app.remove(item)
          }
        }
        .padding(.horizontal, -8)

        p.line.frame(height: 1)

        // OCR / Content box
        VStack(alignment: .leading, spacing: 8) {
          Text(item.path == nil ? "CONTENT" : "APPLE VISION OCR")
            .font(.system(size: 10, weight: .semibold))
            .tracking(1)
            .foregroundStyle(p.muted)
          Text(item.text.isEmpty ? "No text detected" : item.text)
            .font(.system(size: 11.5, design: item.bucket == "Code" ? .monospaced : .default))
            .foregroundStyle(item.text.isEmpty ? p.muted : p.ink.opacity(0.9))
            .textSelection(.enabled)
            .lineSpacing(3.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(p.bg.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.line, lineWidth: 1))
        }
      }
      .padding(16)
    }
    .task(id: item.id) {
      guard let path = item.path else {
        previewImage = nil
        return
      }
      let cg = await Task.detached(priority: .userInitiated) {
        previewCG(path)
      }.value
      if !Task.isCancelled {
        previewImage = cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
      }
    }
    .onDisappear { previewImage = nil }
  }
}

struct Preferences: View {
  @ObservedObject var app: App
  @Binding var theme: String
  @AppStorage("downloads") var downloads = false
  @ViewState var login = SMAppService.mainApp.status == .enabled
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Picker("Appearance", selection: $theme) {
        ForEach(["System", "Obsidian Dark", "Warm Paper Light"], id: \.self) { Text($0) }
      }
      Divider()
      Text("Watched folders").bold()
      Text(app.folder.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
      Toggle("Also watch ~/Downloads", isOn: $downloads).onChange(of: downloads) {
        app.watch()
        Task { await app.scan(initial: true) }
      }
      Toggle(
        "Launch at Login",
        isOn: Binding(
          get: { login },
          set: { value in
            do {
              if value {
                try SMAppService.mainApp.register()
              } else {
                try SMAppService.mainApp.unregister()
              }
              login = SMAppService.mainApp.status == .enabled
              if value && !login { app.message = "Allow Stash in System Settings → Login Items" }
            } catch { app.fail(error) }
          }))
      Divider()
      Text(app.stats).font(.caption).monospacedDigit()
      HStack {
        Button("Re-scan Folder") { Task { await app.scan(all: true) } }
        Button("Prune Missing Files") { app.remove(nil) }
      }.buttonStyle(.bordered)
    }.padding(20).frame(width: 365).task { app.stats = await app.index.stats() }
  }
}
