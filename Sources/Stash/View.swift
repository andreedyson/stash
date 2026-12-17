import SwiftUI
import UniformTypeIdentifiers
import Vault

extension Color {
  init(hex: String) {
    let n = Int(hex.suffix(6), radix: 16) ?? 0
    self.init(
      red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
  }
}

struct Palette {
  let dark: Bool
  var bg: Color { Color(hex: dark ? "0B0B0C" : "F6F5F0") }
  var surface: Color { Color(hex: dark ? "131315" : "EDECE5") }
  var ink: Color { Color(hex: dark ? "F3F2EE" : "151513") }
  var muted: Color { Color(hex: dark ? "8A8984" : "6C6B65") }
  var accent: Color { Color(hex: dark ? "34D399" : "15803D") }
  var line: Color { ink.opacity(0.08) }
}

@MainActor private let cache: NSCache<NSString, NSImage> = {
  let cache = NSCache<NSString, NSImage>()
  cache.countLimit = 12
  cache.totalCostLimit = 4_000_000
  return cache
}()

@MainActor func clearImageCaches() {
  cache.removeAllObjects()
}

@MainActor private func thumbnail(_ id: String) -> NSImage? {
  if let cached = cache.object(forKey: id as NSString) { return cached }
  guard let image = downsampledImage(at: thumb(id), maxPixelSize: 420) else { return nil }
  let w = Int(image.size.width)
  let h = Int(image.size.height)
  cache.setObject(image, forKey: id as NSString, cost: max(1, w * h * 4))
  return image
}

private struct IconButton: View {
  let symbol: String
  let help: String
  let p: Palette
  let action: () -> Void
  @ViewState private var hover = false
  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(hover ? p.ink : p.muted)
        .frame(width: 28, height: 28)
        .background(hover ? p.ink.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }
    .help(help)
    .onHover { hover = $0 }
  }
}

private struct BucketTab: View {
  let title: String
  let active: Bool
  let p: Palette
  let action: () -> Void
  @ViewState private var hover = false
  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 12, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? p.ink : hover ? p.ink.opacity(0.8) : p.muted)
        .frame(height: 36)
        .overlay(alignment: .bottom) {
          if active { p.accent.frame(height: 2) }
        }
        .contentShape(Rectangle())
    }
    .onHover { hover = $0 }
  }
}

struct Tile: View {
  let item: Item
  let p: Palette
  let selected: Bool
  @ViewState private var hover = false
  var body: some View {
    Group {
      if item.path != nil, let image = thumbnail(item.id) {
        Image(nsImage: image).resizable().scaledToFill().frame(
          minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
      } else {
        VStack(alignment: .leading, spacing: 10) {
          Text(item.link?.host ?? item.bucket)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(p.accent)
          Text(item.link == nil ? item.text : item.title)
            .font(
              .system(
                size: 15, weight: .medium, design: item.bucket == "Code" ? .monospaced : .serif)
            )
            .lineSpacing(3)
            .lineLimit(6)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(p.surface)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .overlay(alignment: .bottomLeading) {
      if hover {
        LinearGradient(
          colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom
        )
        .frame(height: 52)
        .overlay(alignment: .bottomLeading) {
          Text(item.title)
            .lineLimit(1)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.95))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
        .allowsHitTesting(false)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 10))
    .overlay {
      RoundedRectangle(cornerRadius: 10)
        .strokeBorder(
          selected ? p.accent : p.ink.opacity(hover ? 0.22 : 0.09),
          lineWidth: selected ? 2 : 1
        )
    }
    .animation(.easeOut(duration: 0.14), value: hover)
    .onHover { hover = $0 }
  }
}

struct VaultView: View {
  @ObservedObject var app: App
  @Environment(\.colorScheme) var scheme
  @AppStorage("theme") var theme = "System"
  @FocusState var focused: Bool
  @ViewState var targeted = false
  var p: Palette { Palette(dark: theme == "System" ? scheme == .dark : theme == "Obsidian Dark") }
  let tones = ["All", "dark", "paper", "amber", "emerald"]

  var body: some View {
    ZStack(alignment: .bottom) {
      VStack(spacing: 0) {
        // Top search bar aligned cleanly on the same row as macOS traffic lights
        HStack(spacing: 10) {
          Image(systemName: "magnifyingglass")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(p.muted)
          TextField("Search screenshots, OCR text, links, or colors…", text: $app.query)
            .textFieldStyle(.plain)
            .focused($focused)
            .font(.system(size: 14))
          if !app.query.isEmpty {
            Button {
              app.query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(p.muted)
            }
            .help("Clear search")
          }
          if app.busy > 0 {
            Text("Indexing \(app.busy)")
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(p.accent)
              .padding(.horizontal, 7)
              .padding(.vertical, 3)
              .background(p.accent.opacity(0.12), in: Capsule())
          }
          Text("⌘K")
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(p.muted)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(p.surface, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(p.line))
          IconButton(symbol: "plus", help: "Clip Clipboard (⌘⇧S)", p: p) {
            app.clip()
          }
          IconButton(symbol: "gearshape", help: "Settings", p: p) {
            app.settings.toggle()
          }
          .popover(isPresented: $app.settings) { Preferences(app: app, theme: $theme) }
        }
        .padding(.leading, 80)
        .padding(.trailing, 14)
        .frame(height: 52)

        p.line.frame(height: 1)

        // Bucket tabs + Tone filter dots
        HStack(spacing: 18) {
          ForEach(["All", "UI & Design", "Receipts", "Links", "Code"], id: \.self) { b in
            BucketTab(title: b, active: app.bucket == b, p: p) {
              app.bucket = b
            }
          }
          Spacer()
          if !app.items.isEmpty {
            Text("\(app.items.count)")
              .font(.system(size: 11, design: .monospaced))
              .foregroundStyle(p.muted.opacity(0.75))
              .padding(.trailing, 4)
          }
          Text("Tone")
            .font(.system(size: 11))
            .foregroundStyle(p.muted)
          HStack(spacing: 9) {
            ForEach(tones.indices, id: \.self) { j in
              Button {
                app.shade = tones[j]
              } label: {
                Circle()
                  .fill(Color(hex: ["18181b", "18181b", "f1efe8", "fb923c", "34d399"][j]))
                  .overlay {
                    if j == 0 {
                      Circle().fill(
                        AngularGradient(
                          colors: [.black, .white, .mint, .orange, .black], center: .center))
                    }
                  }
                  .overlay(Circle().strokeBorder(p.ink.opacity(0.28), lineWidth: 1))
                  .frame(width: 12, height: 12)
                  .overlay {
                    if app.shade == tones[j] {
                      Circle().stroke(p.ink, lineWidth: 1.5).padding(-3)
                    }
                  }
                  .padding(2)
                  .contentShape(Circle())
              }
              .help("Tone: " + tones[j].capitalized)
            }
          }
        }
        .padding(.horizontal, 16)

        p.line.frame(height: 1)

        if !app.message.isEmpty {
          HStack(spacing: 8) {
            Text(app.message).font(.system(size: 12)).foregroundStyle(p.ink)
            Spacer()
            Button {
              app.message = ""
            } label: {
              Image(systemName: "xmark").font(.system(size: 11)).foregroundStyle(p.muted)
            }
          }
          .padding(.horizontal, 16)
          .padding(.vertical, 8)
          .background(p.surface)
          p.line.frame(height: 1)
        }

        // Main canvas + Slide-over Inspector
        HStack(spacing: 0) {
          if app.items.isEmpty {
            VStack(spacing: 14) {
              Text(
                app.busy > 0
                  ? "Reading screenshots…"
                  : app.query.isEmpty && app.bucket == "All" && app.shade == "All"
                    ? "Your vault is empty" : "No local matches"
              )
              .font(.system(size: 20, weight: .medium, design: .serif))
              .foregroundStyle(p.ink)
              if !app.query.isEmpty || app.bucket != "All" || app.shade != "All" {
                Button("Reset Filters") {
                  app.query = ""
                  app.bucket = "All"
                  app.shade = "All"
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.accent)
              } else {
                HStack(spacing: 18) {
                  Button("Scan Screenshots Now") { Task { await app.scan(all: true) } }
                  Button("Clip Clipboard") { app.clip() }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.accent)
              }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          } else {
            grid
          }
          if let i = app.current {
            HStack(spacing: 0) {
              p.line.frame(width: 1)
              Inspector(app: app, item: i, p: p)
                .frame(width: 304)
                .background(p.surface)
            }
            .id(i.id)
            .transition(.move(edge: .trailing))
          }
        }
        .clipped()
        .animation(.easeOut(duration: 0.18), value: app.selected != nil)
      }

      if let toast = app.toastText {
        HStack(spacing: 7) {
          Circle().fill(p.accent).frame(width: 6, height: 6)
          Text(toast).font(.system(size: 12, weight: .medium)).foregroundStyle(p.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(p.surface, in: Capsule())
        .overlay(Capsule().stroke(p.ink.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(p.dark ? 0.45 : 0.12), radius: 12, y: 4)
        .padding(.bottom, 18)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
        .allowsHitTesting(false)
      }
    }
    .animation(.easeOut(duration: 0.16), value: app.toastText)
    .ignoresSafeArea(.container, edges: .top)
    .frame(minWidth: 760, minHeight: 480)
    .background(p.bg)
    .foregroundStyle(p.ink)
    .tint(p.accent)
    .buttonStyle(.plain)
    .preferredColorScheme(theme == "System" ? nil : p.dark ? .dark : .light)
    .onAppear { focused = true }
    .onChange(of: app.focus) { focused = true }
    .overlay {
      if targeted {
        RoundedRectangle(cornerRadius: 12)
          .strokeBorder(p.accent, lineWidth: 3)
          .padding(4)
      }
    }
    .onDrop(of: [.fileURL, .url, .image, .plainText], isTargeted: $targeted) { providers in
      for provider in providers {
        guard
          let type = [UTType.fileURL, .url, .image, .plainText].first(where: {
            provider.hasItemConformingToTypeIdentifier($0.identifier)
          })
        else { continue }
        provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
          guard let data else { return }
          Task { @MainActor in
            if type == .image {
              App.shared.capture(data: data)
            } else if let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
              App.shared.capture(url)
            } else {
              App.shared.stash(String(decoding: data, as: UTF8.self))
            }
          }
        }
      }
      return true
    }
  }

  var grid: some View {
    GeometryReader { geo in
      let cols = max(2, min(5, Int((geo.size.width + 12) / 245)))
      let spacing: CGFloat = 12
      let padding: CGFloat = 16
      let width = max(1, (geo.size.width - padding * 2 - spacing * CGFloat(cols - 1)) / CGFloat(cols))
      ScrollViewReader { proxy in
        ScrollView {
          HStack(alignment: .top, spacing: spacing) {
            ForEach(0..<cols, id: \.self) { column in
              LazyVStack(spacing: spacing) {
                ForEach(
                  stride(from: column, to: app.items.count, by: cols).map { app.items[$0] }
                ) { i in
                  Tile(item: i, p: p, selected: app.selected == i.id)
                    .frame(width: width, height: width / max(0.5, min(i.ratio, 2.4)))
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                      app.selected = i.id
                      focused = false
                      app.openItem(i)
                    }
                    .onTapGesture {
                      app.selected = i.id
                      focused = false
                    }
                    .id(i.id)
                }
              }
              .frame(width: width)
            }
          }
          .padding(padding)
        }
        .onChange(of: app.selected) {
          if let id = app.selected {
            withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
          }
        }
        .onAppear { app.columns = cols }
        .onChange(of: cols) { app.columns = cols }
      }
    }
  }
}

typealias ViewState<Value> = SwiftUI.State<Value>
