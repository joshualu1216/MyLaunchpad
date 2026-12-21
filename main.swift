// MyLaunchpad — a Launchpad replacement for macOS
// Copyright (c) 2026 JoshuaLu · MIT License (see LICENSE)
// Most of this file was written with the help of Claude (Anthropic); see "AI Assistance Disclosure" in the README.
// Note: the UI strings and code comments are in Traditional Chinese.

import SwiftUI
import AppKit
import Carbon.HIToolbox
import ServiceManagement
import Combine
import CoreImage

// MARK: - 資料模型
struct AppEntry: Identifiable, Hashable { let id: String; let name: String }   // id = App 路徑
struct Folder: Codable, Identifiable { var id: String; var name: String; var apps: [String] }
struct Saved: Codable { var order: [String]; var folders: [Folder] }

extension Notification.Name {
    static let didShow = Notification.Name("didShow")
}

enum Pref {
    static let hotCorner = "hotCorner", corner = "corner", delay = "delay", zone = "zone"
    static let closeOther = "closeOther", anim = "anim", glass = "glass", wall = "wall", blur = "blur"
}

let debugOn = ProcessInfo.processInfo.environment["LP_DEBUG"] != nil
func dlog(_ s: String) { if debugOn { print("[LP]", s); fflush(stdout) } }

// 動畫秒數（選單可調）；0 = 無動畫
var animDur: Double { UserDefaults.standard.double(forKey: Pref.anim) }
var spring: Animation {
    let d = animDur
    return d <= 0 ? Animation.linear(duration: 0.001) : Animation.spring(response: 0.2 + d, dampingFraction: 0.88)
}
// 選單列、Dock 佔掉的邊界，版面會自動避開
struct Insets { var top: CGFloat = 0; var bottom: CGFloat = 0; var side: CGFloat = 0 }
var screenInsets = Insets()

// 圖示快取
enum Icons {
    static var cache: [String: NSImage] = [:]
    static func get(_ path: String) -> NSImage {
        if let i = cache[path] { return i }
        let i = NSWorkspace.shared.icon(forFile: path)
        cache[path] = i
        return i
    }
}

// order 內的 key："a:/路徑" 代表 App，"f:uuid" 代表資料夾
extension String {
    var isAppKey: Bool { hasPrefix("a:") }
    var isFolderKey: Bool { hasPrefix("f:") }
    var payload: String { String(dropFirst(2)) }   // 去掉前綴，取出路徑或資料夾 id
}

final class Store: ObservableObject {
    @Published var apps: [String: AppEntry] = [:]
    @Published var folders: [String: Folder] = [:]
    @Published var order: [String] = []
    @Published var openFolder: String? = nil
    @Published var editing = false

    private var saveURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyLaunchpad")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("layout.json")
    }

    static func scan() -> [String: AppEntry] {
        var found: [String: AppEntry] = [:]
        let dirs = ["/Applications", "/System/Applications",
                    "/System/Cryptexes/App/System/Applications",
                    NSHomeDirectory() + "/Applications"]
        for d in dirs {
            guard let e = FileManager.default.enumerator(
                at: URL(fileURLWithPath: d), includingPropertiesForKeys: nil,
                options: [.skipsPackageDescendants, .skipsHiddenFiles]) else { continue }
            for case let u as URL in e {
                if e.level > 2 { e.skipDescendants(); continue }
                if u.pathExtension == "app" {
                    let name = FileManager.default.displayName(atPath: u.path)
                        .replacingOccurrences(of: ".app", with: "")
                    found[u.path] = AppEntry(id: u.path, name: name)
                }
            }
        }
        return found
    }

    func load() {
        var saved = Saved(order: [], folders: [])
        if let data = try? Data(contentsOf: saveURL),
           let s = try? JSONDecoder().decode(Saved.self, from: data) { saved = s }
        apply(Store.scan(), saved)
    }

    var lastScan = Date.distantPast
    func refreshAsync() {
        guard Date().timeIntervalSince(lastScan) > 30 else { return }
        lastScan = Date()
        DispatchQueue.global(qos: .utility).async {
            let found = Store.scan()
            DispatchQueue.main.async {
                if Set(found.keys) != Set(self.apps.keys) {
                    self.apply(found, Saved(order: self.order, folders: Array(self.folders.values)))
                }
            }
        }
    }

    func apply(_ found: [String: AppEntry], _ saved: Saved) {
        apps = found
        var fs: [String: Folder] = [:]
        for var f in saved.folders {
            f.apps = f.apps.filter { found[$0] != nil }
            if f.apps.count >= 2 { fs[f.id] = f }
        }
        folders = fs
        let inFolders = Set(fs.values.flatMap { $0.apps })
        var ord = saved.order.filter { k in
            if k.isFolderKey { return fs[k.payload] != nil }
            let p = k.payload
            return found[p] != nil && !inFolders.contains(p)
        }
        let known = Set(ord)
        let newcomers = found.values
            .filter { !known.contains("a:" + $0.id) && !inFolders.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        ord += newcomers.map { "a:" + $0.id }
        order = ord
        save()
    }

    func save() {
        let s = Saved(order: order, folders: Array(folders.values))
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: saveURL) }
    }

    func move(_ key: String, to index: Int) {
        guard let from = order.firstIndex(of: key), from != index else { return }
        let item = order.remove(at: from)
        order.insert(item, at: min(max(index, 0), order.count))
    }

    func merge(_ dragged: String, into target: String) {
        guard dragged != target, order.contains(dragged), order.contains(target) else { return }
        guard dragged.isAppKey, let ti = order.firstIndex(of: target) else { save(); return }
        let p = dragged.payload
        if target.isFolderKey {
            folders[target.payload]?.apps.append(p)
        } else {
            let id = UUID().uuidString
            folders[id] = Folder(id: id, name: "新資料夾", apps: [target.payload, p])
            order[ti] = "f:" + id
        }
        order.removeAll { $0 == dragged }
        save()
    }

    func remove(_ p: String, from fid: String) {
        guard var f = folders[fid] else { return }
        let idx = (order.firstIndex(of: "f:" + fid) ?? order.count - 1) + 1
        f.apps.removeAll { $0 == p }
        order.insert("a:" + p, at: min(idx, order.count))
        if f.apps.count <= 1 {
            if let last = f.apps.first { order.insert("a:" + last, at: min(idx, order.count)) }
            folders[fid] = nil
            order.removeAll { $0 == "f:" + fid }
        } else { folders[fid] = f }
        openFolder = nil
        save()
    }

    func purge(_ p: String) {
        apps[p] = nil
        order.removeAll { $0 == "a:" + p }
        for (fid, var f) in folders where f.apps.contains(p) {
            f.apps.removeAll { $0 == p }
            if f.apps.count <= 1 {
                if let l = f.apps.first, let i = order.firstIndex(of: "f:" + fid) { order[i] = "a:" + l }
                else { order.removeAll { $0 == "f:" + fid } }
                folders[fid] = nil
            } else { folders[fid] = f }
        }
        openFolder = nil
        save()
    }

    func rename(_ id: String, _ name: String) { folders[id]?.name = name; save() }
}

let store = Store()

func launch(_ path: String) {
    NSWorkspace.shared.open(URL(fileURLWithPath: path))
    delegate.hide()
}

func isDeletable(_ path: String) -> Bool {
    path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/")
}

func confirmDelete(_ path: String) {
    let name = store.apps[path]?.name ?? ""
    let a = NSAlert()
    a.messageText = "要將「\(name)」移到垃圾桶嗎？"
    a.informativeText = "App 會被移到垃圾桶，之後可以從垃圾桶還原。"
    a.addButton(withTitle: "移到垃圾桶")
    a.addButton(withTitle: "取消")
    a.window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
    guard a.runModal() == .alertFirstButtonReturn else { return }
    NSWorkspace.shared.recycle([URL(fileURLWithPath: path)]) { _, error in
        DispatchQueue.main.async {
            if error == nil { withAnimation(spring) { store.purge(path) } }
            else {
                let e = NSAlert()
                e.messageText = "無法移除「\(name)」"
                e.informativeText = error?.localizedDescription ?? ""
                e.window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
                e.runModal()
            }
        }
    }
}

// MARK: - 版面計算
struct Metrics: Equatable {
    let W: CGFloat, H: CGFloat
    let cols: Int, rows: Int
    let marginX: CGFloat, gridTop: CGFloat
    let cellW: CGFloat, cellH: CGFloat, icon: CGFloat
    var per: Int { cols * rows }
    var block: CGFloat { icon + 24 }

    init(_ size: CGSize) {
        let w = size.width, h = size.height
        let c = w >= 1200 ? 7 : (w >= 900 ? 6 : 4)
        let r = h >= 800 ? 5 : (h >= 600 ? 4 : 3)
        let mx = w * 0.08 + screenInsets.side
        let top = screenInsets.top + 100
        let gridH = h - top - 80 - screenInsets.bottom
        let cw = (w - mx * 2) / CGFloat(c)
        let ch = gridH / CGFloat(r)
        W = w; H = h; cols = c; rows = r; marginX = mx; gridTop = top
        cellW = cw; cellH = ch
        icon = min(cw * 0.56, ch * 0.64, 120)
    }

    func localCenter(_ l: Int) -> CGPoint {
        CGPoint(x: marginX + (CGFloat(l % cols) + 0.5) * cellW,
                y: gridTop + (CGFloat(l / cols) + 0.5) * cellH)
    }
    func center(_ i: Int) -> CGPoint {
        var c = localCenter(i % per)
        c.x += CGFloat(i / per) * W
        return c
    }
    func badgeCenter(_ l: Int) -> CGPoint {
        let c = localCenter(l)
        return CGPoint(x: c.x - icon / 2 + 4, y: c.y - block / 2 + 4)
    }
    func hit(_ pt: CGPoint, page: Int, count: Int) -> Int? {
        let lx = pt.x - marginX, ly = pt.y - gridTop
        guard lx >= 0, ly >= 0, lx < cellW * CGFloat(cols), ly < cellH * CGFloat(rows) else { return nil }
        let c = Int(lx / cellW), r = Int(ly / cellH)
        let idx = page * per + r * cols + c
        guard idx < count else { return nil }
        let ctr = localCenter(r * cols + c)
        guard abs(pt.x - ctr.x) <= icon / 2 + 16, abs(pt.y - ctr.y) <= block / 2 + 4 else { return nil }
        return idx
    }
}

// MARK: - 桌布（先處理成模糊版，再墊在 Liquid Glass 底下）
enum Wallpaper {
    static var cache: [String: NSImage] = [:]
    static let blurs: [Double] = [0, 6, 16, 32]

    static func key(_ screen: NSScreen, _ blur: Double) -> String {
        let u = NSWorkspace.shared.desktopImageURL(for: screen)?.path ?? "none"
        return "\(u)|\(blur)|\(Int(screen.frame.width))x\(Int(screen.frame.height))"
    }

    static func load(screen: NSScreen, blur: Double, completion: @escaping (NSImage?) -> Void) {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            dlog("wallpaper: 取不到桌布路徑"); completion(nil); return
        }
        let k = key(screen, blur)
        if let c = cache[k] { completion(c); return }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            dlog("wallpaper: 桌布是資料夾 \(url.path)"); completion(nil); return
        }
        let size = screen.frame.size
        DispatchQueue.global(qos: .userInitiated).async {
            let img = process(url, blur, size)
            DispatchQueue.main.async {
                dlog("wallpaper: \(url.lastPathComponent) 載入=\(img != nil)")
                if let img = img {
                    if cache.count > 3 { cache.removeAll() }
                    cache[k] = img
                }
                completion(img)
            }
        }
    }

    static func process(_ url: URL, _ sigma: Double, _ size: CGSize) -> NSImage? {
        guard let ci = CIImage(contentsOf: url) else { return nil }
        let ext = ci.extent
        guard ext.width > 0, ext.height > 0 else { return nil }
        let px: CGFloat = sigma > 0 ? 1.0 : 2.0
        let tw = size.width * px, th = size.height * px
        let scale = max(tw / ext.width, th / ext.height)
        var out = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let crop = CGRect(x: out.extent.midX - tw / 2, y: out.extent.midY - th / 2, width: tw, height: th)
        if sigma > 0 { out = out.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: crop) }
        else { out = out.cropped(to: crop) }
        guard let cg = CIContext().createCGImage(out, from: crop) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: size.width, height: size.height))
    }
}

// MARK: - 共用狀態
final class UIState: ObservableObject {
    @Published var page = 0
    @Published var query = ""
    @Published var pageCount = 1
    @Published var session = 0
    @Published var draggingKey: String? = nil
    @Published var hoverKey: String? = nil
    @Published var mergeReady = false
    @Published var m = Metrics(CGSize(width: 1470, height: 956))

    var searching: Bool { !query.isEmpty }

    func keys() -> [String] {
        if query.isEmpty { return store.order }
        return store.apps.values
            .filter { $0.name.localizedCaseInsensitiveContains(query) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { "a:" + $0.id }
    }
}
let ui = UIState()

// MARK: - SwiftUI 元件
struct IconView: View {
    let path: String; let size: CGFloat
    var body: some View {
        Image(nsImage: Icons.get(path)).resizable().interpolation(.high)
            .frame(width: size, height: size)
    }
}

struct FolderIcon: View {
    let folder: Folder; let size: CGFloat
    var body: some View {
        let pad = size * 0.11
        let gap = size * 0.04
        let mini = (size - pad * 2 - gap * 2) / 3
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .fill(Color.white.opacity(0.22))
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 0.8)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(mini), spacing: gap), count: 3), spacing: gap) {
                ForEach(Array(folder.apps.prefix(9)), id: \.self) { p in
                    Image(nsImage: Icons.get(p)).resizable().interpolation(.high).frame(width: mini, height: mini)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct ItemView: View {
    @EnvironmentObject var store: Store
    let key: String
    let icon: CGFloat
    let cellW: CGFloat
    let highlight: Bool
    let jiggle: Bool

    var path: String { key.payload }
    var isApp: Bool { key.isAppKey }
    var title: String { isApp ? (store.apps[path]?.name ?? "") : (store.folders[path]?.name ?? "") }

    var body: some View {
        let core = VStack(spacing: 6) {
            ZStack(alignment: .topLeading) {
                if isApp {
                    IconView(path: path, size: icon)
                } else if let f = store.folders[path] {
                    FolderIcon(folder: f, size: icon)
                }
                if store.editing && isApp && isDeletable(path) {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white, Color(white: 0.35))
                        .offset(x: -8, y: -8)
                }
            }
            .frame(width: icon, height: icon)
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.55), radius: 1.5, y: 1)
                .lineLimit(1)
                .frame(width: cellW - 10, height: 18)
        }
        .frame(width: cellW, height: icon + 24)
        .scaleEffect(highlight ? 1.12 : 1)
        if jiggle {
            // 角度由「現在時間」算出來：jiggle 一變成 false，這個分支就直接消失，不可能殘留動畫
            TimelineView(.animation) { ctx in
                core.rotationEffect(.degrees(angle(ctx.date)))
            }
        } else {
            core
        }
    }

    func angle(_ d: Date) -> Double {
        let phase = Double(abs(key.hashValue % 100)) / 100.0 * 6.28
        return sin(d.timeIntervalSinceReferenceDate * 22 + phase) * 1.6
    }
}

// Liquid Glass（macOS 26+，SDK 不夠新時自動退回一般毛玻璃）
struct GlassBG<S: Shape>: ViewModifier {
    let shape: S
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(shape.fill(.ultraThinMaterial))
        }
        #else
        content.background(shape.fill(.ultraThinMaterial))
        #endif
    }
}
extension View {
    func glass<S: Shape>(in shape: S) -> some View { modifier(GlassBG(shape: shape)) }
}

struct Entry: Identifiable { let id: String; let idx: Int }

/// 圖示頁面條：位置由 AppKit 直接用圖層移動，滑動時 SwiftUI 完全不用重繪
struct StripView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState
    var body: some View {
        let m = ui.m
        let keys = ui.keys()
        let entries: [Entry] = keys.enumerated().map { Entry(id: $0.element, idx: $0.offset) }
        ZStack(alignment: .topLeading) {
            ForEach(entries) { e in
                ItemView(key: e.id, icon: m.icon, cellW: m.cellW,
                         highlight: ui.hoverKey == e.id && ui.mergeReady,
                         jiggle: store.editing && e.idx / m.per == ui.page)
                    .position(m.center(e.idx))
                    .opacity(ui.draggingKey == e.id ? 0 : 1)
            }
        }
        .frame(width: m.W * CGFloat(max(1, ui.pageCount)), height: m.H, alignment: .topLeading)
        .id(ui.session)
    }
}

struct FolderOverlay: View {
    @EnvironmentObject var store: Store
    let id: String
    var body: some View {
        if let f = store.folders[id] {
            let colCount = min(max(f.apps.count, 3), 5)
            VStack(spacing: 24) {
                TextField("資料夾名稱", text: Binding(
                    get: { store.folders[id]?.name ?? "" },
                    set: { store.rename(id, $0) }))
                    .textFieldStyle(.plain).multilineTextAlignment(.center)
                    .font(.system(size: 26, weight: .semibold)).foregroundColor(.white)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(120), spacing: 10), count: colCount), spacing: 22) {
                    ForEach(f.apps, id: \.self) { p in
                        VStack(spacing: 6) {
                            IconView(path: p, size: 72)
                            Text(store.apps[p]?.name ?? "").font(.system(size: 12))
                                .foregroundColor(.white).lineLimit(1)
                        }
                        .frame(width: 110).contentShape(Rectangle())
                        .onTapGesture { launch(p) }
                        .contextMenu { Button("移出資料夾") { withAnimation(spring) { store.remove(p, from: id) } } }
                    }
                }
            }
            .padding(.horizontal, 44).padding(.vertical, 38)
            .glass(in: RoundedRectangle(cornerRadius: 40, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 30, y: 12)
            .environment(\.colorScheme, .dark)
            .transition(.scale(scale: 0.92).combined(with: .opacity))
        }
    }
}

/// 上層：搜尋框、頁面圓點、完成按鈕、資料夾面板（只有這些區域會接收滑鼠）
struct OverlayView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                searchBar.padding(.top, screenInsets.top + 28)
                Spacer()
                if ui.pageCount > 1 { dots }
            }
            if store.editing {
                Button { withAnimation(spring) { store.editing = false } } label: {
                    Text("完成").font(.system(size: 14, weight: .medium)).foregroundColor(.white)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                        .glass(in: Capsule())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, screenInsets.top + 26).padding(.trailing, 48 + 34 + 10)   // 讓出右邊齒輪的位置
            }
            // 設定按鈕：彈出和選單列圖示相同的設定選單（位置要和 interactiveRects 一致）
            Button { delegate.popUpSettings() } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 15, weight: .medium)).foregroundColor(.white.opacity(0.85))
                    .frame(width: 34, height: 34)
                    .glass(in: Circle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, screenInsets.top + 28).padding(.trailing, 48)
            if let id = store.openFolder {
                Color.black.opacity(0.35)
                    .onTapGesture { withAnimation(spring) { store.openFolder = nil } }
                    .transition(.opacity)
                FolderOverlay(id: id)
            }
        }
        .frame(width: ui.m.W, height: ui.m.H)
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: .didShow)) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true }
        }
    }

    var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium)).foregroundColor(.white.opacity(0.65))
            TextField("搜尋", text: $ui.query)
                .textFieldStyle(.plain).font(.system(size: 15)).foregroundColor(.white)
                .focused($focused)
                .onSubmit { if ui.searching, let k = ui.keys().first { launch(k.payload) } }
            if ui.searching {
                Image(systemName: "xmark.circle.fill").foregroundColor(.white.opacity(0.55))
                    .onTapGesture { ui.query = "" }
            }
        }
        .padding(.horizontal, 14)
        .frame(width: 300, height: 34)
        .glass(in: Capsule())
    }

    var dots: some View {
        HStack(spacing: 12) {
            ForEach(0..<ui.pageCount, id: \.self) { i in
                Circle().fill(Color.white.opacity(i == ui.page ? 0.95 : 0.35))
                    .frame(width: 8, height: 8)
                    .contentShape(Rectangle().inset(by: -6))
                    .onTapGesture { lp.setPage(i) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .glass(in: Capsule())
        .padding(.bottom, 28 + screenInsets.bottom)
    }
}

// MARK: - AppKit 底層元件
class FlippedView: NSView { override var isFlipped: Bool { true } }

final class PassiveView: FlippedView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class PassiveImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// 只有指定區域會接收滑鼠，其餘穿透到下面的互動層
final class PassHost<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let rects = lp?.interactiveRects() else { return nil }
        for r in rects where r.contains(point) { return super.hitTest(point) }
        return nil
    }
}

/// 負責所有滑鼠與觸控板事件：點擊、滑動翻頁、長按拖曳、拖到 Dock
final class InteractionView: NSView, NSDraggingSource {
    var lastEvent: NSEvent?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with e: NSEvent) { lastEvent = e; lp.down(convert(e.locationInWindow, from: nil)) }
    override func mouseDragged(with e: NSEvent) { lastEvent = e; lp.dragged(convert(e.locationInWindow, from: nil)) }
    override func mouseUp(with e: NSEvent) { lastEvent = e; lp.up(convert(e.locationInWindow, from: nil)) }
    override func scrollWheel(with e: NSEvent) { lp.scroll(e) }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .link, .generic]
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        lp.nativeDragEnded(operation)
    }
}

// MARK: - 控制器
var lp: Launchpad!

final class Launchpad: NSObject {
    enum Mode { case none, undecided, swipe, itemDrag }

    let root = FlippedView()
    let stripBox = PassiveView()
    let interaction = InteractionView()
    let draggedView = PassiveImageView()
    let wallpaperView = PassiveView()
    let dimView = PassiveView()
    let contentBox = FlippedView()
    var wallpaperActive = false
    var lastBgKey = ""
    var needsFreshStrip = false
    var lastBgCheck = Date.distantPast
    var scrollHoriz = true
    var scrollAxisSet = false
    var bg: NSView?
    var stripHost: NSView!
    var overlayHost: NSView!

    var mode: Mode = .none
    var startLoc = CGPoint.zero
    var lastLoc = CGPoint.zero
    var hitIndex: Int? = nil
    var hold: DispatchWorkItem?
    var dragTimer: Timer?
    var edgeSince: Date?
    var hoverSince = Date()
    var currentX: CGFloat = 0
    var swipeVel: CGFloat = 0
    var swipeLastX: CGFloat = 0
    var swipeLastT: CFTimeInterval = 0
    var scrollAcc: CGFloat = 0
    var scrollLast: CGFloat = 0
    var scrollActive = false
    var wheelCooldown = false
    var dockOrient = "bottom"
    var bag = Set<AnyCancellable>()

    // MARK: 建立
    func setup(frame: NSRect) {
        root.frame = frame
        for v in [wallpaperView, dimView] {
            v.frame = root.bounds
            v.autoresizingMask = [.width, .height]
            v.wantsLayer = true
            root.addSubview(v)
        }
        wallpaperView.layer?.contentsGravity = .resizeAspectFill
        wallpaperView.layer?.masksToBounds = true
        wallpaperView.isHidden = true
        dimView.layer?.backgroundColor = NSColor.black.cgColor
        dimView.layer?.opacity = 0
        applyGlass()

        contentBox.frame = root.bounds
        contentBox.autoresizingMask = [.width, .height]
        contentBox.wantsLayer = true
        root.addSubview(contentBox)

        stripBox.frame = NSRect(origin: .zero, size: frame.size)
        stripBox.wantsLayer = true
        let sh = NSHostingView(rootView: StripView(ui: ui).environmentObject(store))
        sh.sizingOptions = []
        sh.frame = NSRect(origin: .zero, size: frame.size)
        stripBox.addSubview(sh)
        stripHost = sh
        contentBox.addSubview(stripBox)

        interaction.frame = root.bounds
        interaction.autoresizingMask = [.width, .height]
        contentBox.addSubview(interaction)

        draggedView.isHidden = true
        draggedView.imageScaling = .scaleProportionallyUpOrDown
        draggedView.wantsLayer = true
        draggedView.layer?.shadowColor = NSColor.black.cgColor
        draggedView.layer?.shadowOpacity = 0.35
        draggedView.layer?.shadowRadius = 12
        draggedView.layer?.shadowOffset = CGSize(width: 0, height: -6)
        draggedView.layer?.masksToBounds = false
        contentBox.addSubview(draggedView)

        let oh = PassHost(rootView: OverlayView(ui: ui).environmentObject(store))
        oh.sizingOptions = []
        oh.frame = root.bounds
        oh.autoresizingMask = [.width, .height]
        contentBox.addSubview(oh)
        overlayHost = oh

        ui.$query.sink { [weak self] _ in DispatchQueue.main.async { self?.queryChanged() } }.store(in: &bag)
        store.$order.sink { [weak self] _ in DispatchQueue.main.async { self?.relayout() } }.store(in: &bag)
        store.$apps.sink { [weak self] _ in DispatchQueue.main.async { self?.relayout() } }.store(in: &bag)
    }

    // Liquid Glass 等級：(名稱, 是否通透, 染色深度)
    static let glassLevels: [(name: String, clear: Bool, tint: CGFloat)] = [
        ("1  通透", true, 0.0), ("2  通透・淡暗", true, 0.18), ("3  通透・深暗", true, 0.38),
        ("4  標準", false, 0.0), ("5  標準・淡暗", false, 0.18), ("6  標準・深暗", false, 0.38)]

    /// 玻璃是「獨立的背景層」，內容不再包在玻璃裡面，減少合成負擔
    func applyGlass() {
        let level = min(max(UserDefaults.standard.integer(forKey: Pref.glass), 0), Self.glassLevels.count - 1)
        let cfgTint = Self.glassLevels[level].tint
        dimView.layer?.opacity = wallpaperActive ? Float(cfgTint) : 0   // 有桌布時，暗度改由桌布上的暗層負責
        dimView.isHidden = !wallpaperActive
        let new: NSView
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let cfg = Self.glassLevels[level]
            let g = NSGlassEffectView(frame: root.bounds)
            g.cornerRadius = 0
            g.style = cfg.clear ? .clear : .regular
            g.tintColor = (!wallpaperActive && cfg.tint > 0) ? NSColor.black.withAlphaComponent(cfg.tint) : nil
            new = g
        } else {
            new = blurFallback()
        }
        #else
        new = blurFallback()
        #endif
        new.frame = root.bounds
        new.autoresizingMask = [.width, .height]
        bg?.removeFromSuperview()
        root.addSubview(new, positioned: .above, relativeTo: dimView)
        bg = new
    }

    /// 讀取桌布 → 模糊處理 → 墊在玻璃底下，呈現「透過 Liquid Glass 看到的桌布」
    func refreshBackground(for screen: NSScreen, force: Bool = false) {
        if !force && Date().timeIntervalSince(lastBgCheck) < 5 { return }   // 每次開啟不必都去查桌布
        lastBgCheck = Date()
        let ud = UserDefaults.standard
        let useWall = ud.bool(forKey: Pref.wall)
        let bi = min(max(ud.integer(forKey: Pref.blur), 0), Wallpaper.blurs.count - 1)
        let blur = Wallpaper.blurs[bi]
        let key = "\(useWall)|\(Wallpaper.key(screen, blur))|\(ud.integer(forKey: Pref.glass))"
        if !force && key == lastBgKey { return }
        lastBgKey = key
        guard useWall else {
            wallpaperActive = false
            wallpaperView.isHidden = true
            applyGlass()
            return
        }
        Wallpaper.load(screen: screen, blur: blur) { [weak self] img in
            guard let self = self else { return }
            if let img = img, let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                self.wallpaperView.layer?.contents = cg
                self.wallpaperView.isHidden = false
                self.wallpaperActive = true
            } else {
                self.wallpaperView.isHidden = true
                self.wallpaperActive = false
            }
            self.applyGlass()
        }
    }

    func blurFallback() -> NSView {
        let fx = NSVisualEffectView(frame: root.bounds)
        fx.material = .fullScreenUI
        fx.blendingMode = .behindWindow
        fx.state = .active
        return fx
    }

    // MARK: 版面與頁面
    func pageCount() -> Int { max(1, Int(ceil(Double(ui.keys().count) / Double(ui.m.per)))) }

    func relayout() {
        let size = root.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let m = Metrics(size)
        if ui.m != m { ui.m = m }
        let pc = pageCount()
        if ui.pageCount != pc { ui.pageCount = pc }
        if ui.page >= pc { ui.page = pc - 1 }
        let boxFrame = NSRect(origin: .zero, size: size)
        if stripBox.frame != boxFrame { stripBox.frame = boxFrame }
        let hostFrame = NSRect(x: 0, y: 0, width: size.width * CGFloat(pc), height: size.height)
        if stripHost.frame != hostFrame { stripHost.frame = hostFrame }
        if mode != .swipe {
            let target = -CGFloat(ui.page) * size.width
            if abs(target - currentX) > 0.5 { setStripX(target, animated: false) }
        }
    }

    func queryChanged() {
        ui.page = 0
        relayout()
        setStripX(0, animated: false)
    }

    /// 直接移動圖層（不經過 SwiftUI），這是滑動順暢的關鍵
    func setStripX(_ x: CGFloat, animated: Bool) {
        guard let layer = stripBox.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if animated {
            let n = layer.presentation()?.value(forKeyPath: "transform.translation.x") as? NSNumber
            let from = n.map { CGFloat($0.doubleValue) } ?? currentX
            let d = max(animDur, 0.001)
            let a = CASpringAnimation(keyPath: "transform.translation.x")
            a.fromValue = from
            a.toValue = x
            a.mass = 1
            a.stiffness = max(460 - d * 600, 200)
            a.damping = 2 * sqrt(a.stiffness) * 0.95
            a.initialVelocity = 0
            a.duration = min(a.settlingDuration, 0.7)
            layer.add(a, forKey: "slide")
        } else {
            layer.removeAnimation(forKey: "slide")
        }
        layer.transform = CATransform3DMakeTranslation(x, 0, 0)
        CATransaction.commit()
        currentX = x
    }

    func setPage(_ np: Int, animated: Bool = true) {
        let n = min(max(np, 0), pageCount() - 1)
        if ui.page != n { ui.page = n }
        setStripX(-CGFloat(n) * ui.m.W, animated: animated && animDur > 0)
    }

    func rubber(_ t: CGFloat) -> CGFloat {
        let last = pageCount() - 1
        if (ui.page <= 0 && t > 0) || (ui.page >= last && t < 0) { return t * 0.3 }
        return t
    }

    // MARK: 滑鼠事件
    func down(_ p: CGPoint) {
        delegate.nativeDragging = false      // 有新的滑鼠按下，就表示沒有系統拖放在進行
        cancelInteraction()
        mode = .undecided
        startLoc = p; lastLoc = p
        let keys = ui.keys()
        hitIndex = ui.m.hit(p, page: ui.page, count: keys.count)
        dlog("press hit=\(String(describing: hitIndex)) editing=\(store.editing)")
        if let idx = hitIndex, !store.editing, !ui.searching, store.openFolder == nil {
            let key = keys[idx]
            let work = DispatchWorkItem { [weak self] in self?.beginHold(key) }
            hold = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        }
    }

    func dragged(_ p: CGPoint) {
        lastLoc = p
        let dx = p.x - startLoc.x, dy = p.y - startLoc.y
        let dist = hypot(dx, dy)
        switch mode {
        case .undecided:
            if store.editing, !ui.searching, dist > 4, let idx = hitIndex, idx < ui.keys().count {
                hold?.cancel()
                beginDrag(ui.keys()[idx])
            } else if dist > 6 {
                hold?.cancel()
                mode = .swipe
                swipeLastX = p.x; swipeLastT = CACurrentMediaTime(); swipeVel = 0
                dlog("swipe start")
                setStripX(-CGFloat(ui.page) * ui.m.W + rubber(dx), animated: false)
            }
        case .swipe:
            let now = CACurrentMediaTime()
            let dt = now - swipeLastT
            if dt > 0.001 {
                swipeVel = swipeVel * 0.6 + CGFloat((p.x - swipeLastX) / dt) * 0.4
                swipeLastX = p.x; swipeLastT = now
            }
            setStripX(-CGFloat(ui.page) * ui.m.W + rubber(dx), animated: false)
        case .itemDrag:
            moveDragged(to: p)
            if let k = ui.draggingKey, k.isAppKey, inDockZone(p) { startNativeDrag(k) }
        case .none:
            break
        }
    }

    func up(_ p: CGPoint) {
        hold?.cancel(); hold = nil
        let m0 = mode
        mode = .none
        switch m0 {
        case .undecided: handleTap(startLoc)
        case .swipe: finishSwipe(dx: p.x - startLoc.x)
        case .itemDrag: finishDrag()
        case .none: break
        }
    }

    /// 清掉任何殘留的互動狀態（視窗關閉、重新按下滑鼠時都會呼叫）
    func cancelInteraction() {
        hold?.cancel(); hold = nil
        dragTimer?.invalidate(); dragTimer = nil
        draggedView.isHidden = true
        edgeSince = nil
        if ui.draggingKey != nil { ui.draggingKey = nil }
        if ui.hoverKey != nil { ui.hoverKey = nil }
        if ui.mergeReady { ui.mergeReady = false }
        if mode == .swipe { setStripX(-CGFloat(ui.page) * ui.m.W, animated: false) }
        mode = .none
    }

    func resetForShow() {
        cancelInteraction()
        if needsFreshStrip { ui.session += 1; needsFreshStrip = false }
        if store.editing { store.editing = false }
        if store.openFolder != nil { store.openFolder = nil }
        if !ui.query.isEmpty { ui.query = "" }
        if ui.page != 0 { ui.page = 0 }
        relayout()
        if abs(currentX) > 0.5 { setStripX(0, animated: false) }
    }

    func resetForHide() {
        if store.editing || ui.draggingKey != nil { needsFreshStrip = true }
        cancelInteraction()
        if store.editing { store.editing = false }
        if store.openFolder != nil { store.openFolder = nil }
    }

    /// 開啟：內容從略大縮回原大小並淡入；關閉：略微放大並淡出（類似原版 Launchpad 的感覺）
    func animateContent(show: Bool, duration d: Double) {
        guard let layer = contentBox.layer else { return }
        layer.removeAnimation(forKey: "pop")
        let bd = layer.bounds
        let dx = bd.midX - layer.anchorPoint.x * bd.width
        let dy = bd.midY - layer.anchorPoint.y * bd.height
        func scaled(_ s: CGFloat) -> CATransform3D {
            let a = CATransform3DMakeTranslation(-dx, -dy, 0)
            let m = CATransform3DMakeScale(s, s, 1)
            let c = CATransform3DMakeTranslation(dx, dy, 0)
            return CATransform3DConcat(CATransform3DConcat(a, m), c)
        }
        let fromT = show ? scaled(1.06) : scaled(1)
        let toT = show ? scaled(1) : scaled(1.05)
        let fromO: Float = show ? 0 : 1
        let toO: Float = show ? 1 : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = toT
        layer.opacity = toO
        CATransaction.commit()
        guard d > 0 else { return }
        let tr = CABasicAnimation(keyPath: "transform")
        tr.fromValue = NSValue(caTransform3D: fromT)
        tr.toValue = NSValue(caTransform3D: toT)
        let op = CABasicAnimation(keyPath: "opacity")
        op.fromValue = fromO
        op.toValue = toO
        let g = CAAnimationGroup()
        g.animations = [tr, op]
        g.duration = d
        // 關閉也要用「結尾減速」的曲線：easeIn 在最後一格速度最快，
        // 內容會從約三成不透明度直接消失，看起來像閃一下
        g.timingFunction = show ? CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
                                : CAMediaTimingFunction(name: .easeOut)
        layer.add(g, forKey: "pop")
    }

    func handleTap(_ p: CGPoint) {
        dlog("tap at \(p)")
        let keys = ui.keys()
        let m = ui.m
        if let idx = m.hit(p, page: ui.page, count: keys.count) {
            let key = keys[idx]
            let name = key.payload
            if key.isFolderKey {
                withAnimation(spring) { store.openFolder = name }
                return
            }
            if store.editing {
                let c = m.badgeCenter(idx - ui.page * m.per)
                if hypot(p.x - c.x, p.y - c.y) < 18, isDeletable(name) { confirmDelete(name) }
            } else {
                launch(name)
            }
        } else {
            if store.editing { withAnimation(spring) { store.editing = false } }
            else { delegate.hide() }
        }
    }

    func finishSwipe(dx: CGFloat) {
        let W = ui.m.W
        let predicted = dx + swipeVel * 0.15
        var np = ui.page
        if dx < -W * 0.15 || predicted < -W * 0.4 { np += 1 }
        else if dx > W * 0.15 || predicted > W * 0.4 { np -= 1 }
        setPage(np)
    }

    // MARK: 觸控板雙指滑動（跟手）
    func scroll(_ e: NSEvent) {
        guard store.openFolder == nil, mode == .none else { return }
        let dx = e.scrollingDeltaX, dy = e.scrollingDeltaY
        if !e.hasPreciseScrollingDeltas {
            let d = abs(dx) > abs(dy) ? dx : dy
            if abs(d) > 0.1, !wheelCooldown {
                wheelCooldown = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.wheelCooldown = false }
                setPage(ui.page + (d < 0 ? 1 : -1))
            }
            return
        }
        if e.momentumPhase != [] { return }
        if e.phase.contains(.began) {
            scrollAcc = 0; scrollLast = 0
            scrollActive = true; scrollAxisSet = false
            dlog("scroll begin")
        }
        guard scrollActive else { return }
        if !scrollAxisSet, dx != 0 || dy != 0 {
            scrollHoriz = abs(dx) >= abs(dy); scrollAxisSet = true
        }
        let d = scrollHoriz ? dx : dy
        if e.phase.contains(.began) || e.phase.contains(.changed) {
            scrollAcc += d
            if d != 0 { scrollLast = d }
            setStripX(-CGFloat(ui.page) * ui.m.W + rubber(scrollAcc), animated: false)
        }
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
            let W = ui.m.W
            var np = ui.page
            if scrollAcc < -W * 0.12 || scrollLast < -6 { np += 1 }
            else if scrollAcc > W * 0.12 || scrollLast > 6 { np -= 1 }
            scrollActive = false
            setPage(np)
        }
    }

    func flipKey(_ d: Int) {
        guard !ui.searching, store.openFolder == nil, ui.draggingKey == nil else { return }
        setPage(ui.page + d)
    }

    func escape() {
        if store.editing { withAnimation(spring) { store.editing = false } }
        else if store.openFolder != nil { withAnimation(spring) { store.openFolder = nil } }
        else if ui.searching { ui.query = "" }
        else { delegate.hide() }
    }

    // MARK: 長按與拖曳排序
    func beginHold(_ key: String) {
        guard mode == .undecided else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        withAnimation(.easeOut(duration: 0.2)) { store.editing = true }
        beginDrag(key)
    }

    func beginDrag(_ key: String) {
        let m = ui.m
        let img: NSImage
        if key.isAppKey {
            img = Icons.get(key.payload)
        } else if let f = store.folders[key.payload] {
            let size = m.icon
            img = MainActor.assumeIsolated {
                let r = ImageRenderer(content: FolderIcon(folder: f, size: size))
                r.scale = 2
                return r.nsImage ?? NSImage()
            }
        } else { return }
        mode = .itemDrag
        dlog("drag begin \(key)")
        draggedView.image = img
        let s = m.icon * 1.15
        draggedView.frame = NSRect(x: lastLoc.x - s / 2, y: lastLoc.y - s / 2, width: s, height: s)
        draggedView.isHidden = false
        ui.draggingKey = key
        ui.hoverKey = nil
        ui.mergeReady = false
        edgeSince = nil
        dragTimer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.processDrag() }
        RunLoop.main.add(t, forMode: .common)
        dragTimer = t
    }

    func moveDragged(to p: CGPoint) {
        let s = draggedView.frame.width
        draggedView.setFrameOrigin(NSPoint(x: p.x - s / 2, y: p.y - s / 2))
    }

    func processDrag() {
        guard let dk = ui.draggingKey else { return }
        let m = ui.m
        let loc = lastLoc
        if loc.x < 40 || loc.x > m.W - 40 {
            if edgeSince == nil { edgeSince = Date() }
            else if Date().timeIntervalSince(edgeSince!) > 0.7 {
                setPage(ui.page + (loc.x < 40 ? -1 : 1))
                edgeSince = Date()
            }
            if ui.hoverKey != nil { ui.hoverKey = nil; ui.mergeReady = false }
            return
        }
        edgeSince = nil
        let keys = store.order
        guard let idx = m.hit(loc, page: ui.page, count: keys.count), keys[idx] != dk else {
            if ui.hoverKey != nil { withAnimation(.easeOut(duration: 0.15)) { ui.hoverKey = nil; ui.mergeReady = false } }
            return
        }
        let tk = keys[idx]
        let dx = abs(loc.x - m.localCenter(idx - ui.page * m.per).x)
        if dx < m.icon * 0.32 && dk.isAppKey {
            if ui.hoverKey != tk {
                ui.hoverKey = tk; hoverSince = Date(); ui.mergeReady = false
            } else if !ui.mergeReady, Date().timeIntervalSince(hoverSince) > 0.45 {
                withAnimation(.easeOut(duration: 0.15)) { ui.mergeReady = true }
            }
        } else {
            if ui.hoverKey != nil { ui.hoverKey = nil; ui.mergeReady = false }
            withAnimation(spring) { store.move(dk, to: idx) }
        }
    }

    func finishDrag() {
        dragTimer?.invalidate(); dragTimer = nil
        draggedView.isHidden = true
        dlog("drag end merge=\(ui.mergeReady)")
        if ui.mergeReady, let target = ui.hoverKey, let dk = ui.draggingKey {
            withAnimation(spring) { store.merge(dk, into: target) }
        } else {
            store.save()
        }
        withAnimation(spring) {
            ui.draggingKey = nil; ui.hoverKey = nil; ui.mergeReady = false
        }
        edgeSince = nil
    }

    // MARK: 拖到 Dock（交給系統的拖放）
    func inDockZone(_ p: CGPoint) -> Bool {
        let m = ui.m
        switch dockOrient {
        case "left": return p.x <= max(screenInsets.side, 8)
        case "right": return p.x >= m.W - max(screenInsets.side, 8)
        default: return p.y >= m.H - max(screenInsets.bottom, 8)
        }
    }

    func startNativeDrag(_ key: String) {
        guard key.isAppKey, let ev = interaction.lastEvent else { return }
        let path = key.payload
        dlog("native drag start \(path)")
        dragTimer?.invalidate(); dragTimer = nil
        draggedView.isHidden = true
        ui.draggingKey = nil; ui.hoverKey = nil; ui.mergeReady = false
        mode = .none
        delegate.nativeDragging = true
        let item = NSDraggingItem(pasteboardWriter: URL(fileURLWithPath: path) as NSURL)
        let s = ui.m.icon
        item.setDraggingFrame(NSRect(x: lastLoc.x - s / 2, y: lastLoc.y - s / 2, width: s, height: s),
                              contents: Icons.get(path))
        interaction.beginDraggingSession(with: [item], event: ev, source: interaction)
    }

    func nativeDragEnded(_ op: NSDragOperation) {
        dlog("native drag ended op=\(op.rawValue)")
        delegate.nativeDragging = false
        if delegate.isShown && !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
    }

    // MARK: 哪些區域交給 SwiftUI 上層處理
    func interactiveRects() -> [NSRect] {
        let m = ui.m
        if store.openFolder != nil { return [NSRect(x: 0, y: 0, width: m.W, height: m.H)] }
        var r: [NSRect] = []
        r.append(NSRect(x: (m.W - 300) / 2 - 10, y: screenInsets.top + 28 - 10, width: 320, height: 54))
        if ui.pageCount > 1 {
            let w = CGFloat(ui.pageCount) * 20 + 50
            r.append(NSRect(x: (m.W - w) / 2, y: m.H - (28 + screenInsets.bottom) - 46, width: w, height: 56))
        }
        // 右上角設定按鈕（34×34，距右邊 48、距上方 28，四周多留 6 點）
        r.append(NSRect(x: m.W - 48 - 34 - 6, y: screenInsets.top + 28 - 6, width: 46, height: 46))
        if store.editing {
            r.append(NSRect(x: m.W - (48 + 34 + 10) - 120, y: screenInsets.top + 26 - 8, width: 130, height: 54))
        }
        return r
    }
}

// MARK: - 視窗、熱角、快捷鍵、選單列
final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var window: KeyWindow!
    var statusItem: NSStatusItem!
    var isShown = false
    var nativeDragging = false
    var cornerSince: Date? = nil
    var otherSince: Date? = nil
    var armed = true
    var otherArmed = true
    var hotKeyRef: EventHotKeyRef?

    // 熱角設定快取
    var frames: [NSRect] = []
    var cfgEnabled = true
    var cfgCorner = 1
    var cfgDelay = 0.05
    var cfgZone: CGFloat = 24
    var cfgCloseOther = true

    static let zones: [Double] = [6, 24, 48, 96]
    static let anims: [Double] = [0, 0.14, 0.2, 0.3]
    static let delays: [Double] = [0, 0.05, 0.12]

    func applicationDidFinishLaunching(_ n: Notification) {
        UserDefaults.standard.register(defaults: [
            Pref.hotCorner: true, Pref.corner: 1, Pref.delay: 0, Pref.glass: 4, Pref.zone: 24.0,
            Pref.anim: 0.2, Pref.closeOther: true, Pref.wall: true, Pref.blur: 2])
        reloadConfig()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.reloadConfig() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.reloadConfig() }

        store.load()
        for p in store.apps.keys { _ = Icons.get(p) }

        let frame = NSScreen.main!.frame
        window = KeyWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)   // 比 Dock 低一層
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false

        lp = Launchpad()
        lp.setup(frame: NSRect(origin: .zero, size: frame.size))
        window.contentView = lp.root
        lp.refreshBackground(for: NSScreen.main!, force: true)

        setupStatusItem()
        registerHotKey()
        installEventMonitor()
        let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)

        // 預熱：先在看不見的狀態下渲染一次
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            if !self.isShown { self.window.orderOut(nil) }
            self.window.ignoresMouseEvents = false
        }
    }

    func reloadConfig() {
        let ud = UserDefaults.standard
        cfgEnabled = ud.bool(forKey: Pref.hotCorner)
        cfgCorner = ud.integer(forKey: Pref.corner)
        cfgDelay = ud.double(forKey: Pref.delay)
        cfgZone = CGFloat(ud.double(forKey: Pref.zone))
        cfgCloseOther = ud.bool(forKey: Pref.closeOther)
        frames = NSScreen.screens.map { $0.frame }
    }

    // MARK: 顯示與隱藏
    func show() {
        dlog("show editing=\(store.editing) native=\(nativeDragging)")
        nativeDragging = false
        let p = NSEvent.mouseLocation
        let s = NSScreen.screens.first { $0.frame.insetBy(dx: -2, dy: -2).contains(p) } ?? NSScreen.main!
        let vis = s.visibleFrame
        screenInsets = Insets(top: max(0, s.frame.maxY - vis.maxY),
                              bottom: max(0, vis.minY - s.frame.minY),
                              side: max(vis.minX - s.frame.minX, s.frame.maxX - vis.maxX))
        window.ignoresMouseEvents = false
        if window.frame != s.frame { window.setFrame(s.frame, display: false) }
        isShown = true
        otherArmed = false
        lp.resetForShow()

        let d = animDur
        if d <= 0 { window.alphaValue = 1 }
        else if !window.isVisible { window.alphaValue = 0 }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        lp.animateContent(show: true, duration: d * 1.3)
        if d > 0 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = d
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.window.animator().alphaValue = 1
            }
        }
        NotificationCenter.default.post(name: .didShow, object: nil)

        // 次要工作延後處理，不擋住開啟動畫
        DispatchQueue.main.async {
            lp.dockOrient = UserDefaults(suiteName: "com.apple.dock")?.string(forKey: "orientation") ?? "bottom"
            lp.refreshBackground(for: s)
            store.refreshAsync()
        }
    }

    func hide() {
        if isShown && nativeDragging { dlog("hide 被擋住：nativeDragging") }
        guard isShown, !nativeDragging else { return }
        dlog("hide editing=\(store.editing)")
        isShown = false
        lp.resetForHide()
        let d = animDur
        if d <= 0 {
            window.alphaValue = 0
            window.orderOut(nil)
        } else {
            lp.animateContent(show: false, duration: d)
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = d
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)   // 結尾減速，避免最後一格突然消失
                self.window.animator().alphaValue = 0
            }, completionHandler: {
                if !self.isShown { self.window.orderOut(nil) }
            })
        }
    }

    func toggle() { isShown ? hide() : show() }
    func applicationDidResignActive(_ n: Notification) { hide() }

    // MARK: 熱角
    func tick() {
        guard cfgEnabled || cfgCloseOther else { cornerSince = nil; otherSince = nil; return }
        let p = NSEvent.mouseLocation
        guard let f = frames.first(where: { $0.insetBy(dx: -2, dy: -2).contains(p) }) else { return }
        let z = cfgZone
        let r = p.x >= f.maxX - z, l = p.x <= f.minX + z
        let t = p.y >= f.maxY - z, b = p.y <= f.minY + z
        let hot: Bool
        switch cfgCorner {
        case 0: hot = l && t
        case 1: hot = r && t
        case 2: hot = l && b
        default: hot = r && b
        }
        let anyCorner = (l && t) || (r && t) || (l && b) || (r && b)
        let other = anyCorner && !hot

        // 按著滑鼠時一律不觸發；而且必須先離開角落、再進入，才會重新觸發
        if NSEvent.pressedMouseButtons != 0 {
            if hot { armed = false }
            if other { otherArmed = false }
            cornerSince = nil; otherSince = nil
            return
        }

        if cfgEnabled {
            if hot {
                if cornerSince == nil { cornerSince = Date() }
                if armed, Date().timeIntervalSince(cornerSince!) >= cfgDelay {
                    armed = false
                    dlog("hot corner triggered")
                    toggle()
                }
            } else { cornerSince = nil; armed = true }
        }

        if cfgCloseOther {
            if isShown && other {
                if otherSince == nil { otherSince = Date() }
                if otherArmed, Date().timeIntervalSince(otherSince!) >= cfgDelay {
                    otherArmed = false
                    dlog("other corner -> hide")
                    hide()
                }
            } else {
                otherSince = nil
                if !other { otherArmed = true }
            }
        }
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { delegate.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4D4C4B31), id: 1)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id,
                            GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func installEventMonitor() {
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in
            guard let self = self, self.isShown else { return e }
            switch e.keyCode {
            case 53: lp.escape(); return nil
            case 123: lp.flipKey(-1)
            case 124: lp.flipKey(1)
            default: break
            }
            return e
        }
    }

    // MARK: 選單列
    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "Launchpad")
        let m = NSMenu(); m.delegate = self
        statusItem.menu = m
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ sel: Selector, on: Bool = false, tag: Int = 0, to m: NSMenu) {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = self; it.state = on ? .on : .off; it.tag = tag
            m.addItem(it)
        }
        func submenu(_ title: String, _ items: [(String, Selector, Bool)], to m: NSMenu) {
            let sub = NSMenu()
            for (i, it) in items.enumerated() { add(it.0, it.1, on: it.2, tag: i, to: sub) }
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            parent.submenu = sub
            m.addItem(parent)
        }
        let ud = UserDefaults.standard
        if !isShown {   // 已經顯示時不需要這一項（從畫面裡的設定按鈕打開選單時）
            add("顯示 Launchpad（⌃⌥空白鍵）", #selector(showFromMenu), to: menu)
            menu.addItem(.separator())
        }
        add("啟用熱角", #selector(toggleHotCorner), on: ud.bool(forKey: Pref.hotCorner), to: menu)
        add("移到其他角落時關閉", #selector(toggleCloseOther), on: ud.bool(forKey: Pref.closeOther), to: menu)
        submenu("熱角位置", ["左上角", "右上角", "左下角", "右下角"].enumerated().map {
            ($1, #selector(pickCorner(_:)), ud.integer(forKey: Pref.corner) == $0) }, to: menu)
        submenu("觸發速度", ["即時", "快", "標準"].enumerated().map {
            ($1, #selector(pickDelay(_:)), abs(ud.double(forKey: Pref.delay) - Self.delays[$0]) < 0.001) }, to: menu)
        submenu("觸發範圍", ["小（6 點）", "中（24 點）", "大（48 點）", "特大（96 點）"].enumerated().map {
            ($1, #selector(pickZone(_:)), abs(ud.double(forKey: Pref.zone) - Self.zones[$0]) < 0.5) }, to: menu)
        submenu("動畫速度", ["無動畫", "快", "標準", "慢"].enumerated().map {
            ($1, #selector(pickAnim(_:)), abs(ud.double(forKey: Pref.anim) - Self.anims[$0]) < 0.001) }, to: menu)
        submenu("Liquid Glass 等級", Launchpad.glassLevels.enumerated().map {
            ($1.name, #selector(pickGlass(_:)), ud.integer(forKey: Pref.glass) == $0) }, to: menu)
        submenu("背景來源", [("桌布 + Liquid Glass", #selector(pickWall(_:)), ud.bool(forKey: Pref.wall)),
                             ("透視後方視窗", #selector(pickWall(_:)), !ud.bool(forKey: Pref.wall))], to: menu)
        submenu("桌布模糊", ["無", "輕", "中", "重"].enumerated().map {
            ($1, #selector(pickBlur(_:)), ud.integer(forKey: Pref.blur) == $0) }, to: menu)
        add("登入時自動啟動", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled, to: menu)
        menu.addItem(.separator())
        add("結束", #selector(quit), to: menu)
    }

    /// 從全螢幕畫面右上角的齒輪按鈕彈出設定選單（內容與選單列圖示的選單相同）
    func popUpSettings() {
        let m = NSMenu()
        menuNeedsUpdate(m)
        let x = window.frame.maxX - 48 - m.size.width            // 選單右緣對齊齒輪右緣
        let y = window.frame.maxY - (screenInsets.top + 28 + 34 + 6)   // 齒輪正下方
        m.popUp(positioning: nil, at: NSPoint(x: x, y: y), in: nil)   // in: nil → 螢幕座標
    }

    @objc func showFromMenu() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.show() } }
    @objc func toggleHotCorner() { flip(Pref.hotCorner) }
    @objc func toggleCloseOther() { flip(Pref.closeOther) }
    func flip(_ key: String) { let ud = UserDefaults.standard; ud.set(!ud.bool(forKey: key), forKey: key) }
    @objc func pickCorner(_ s: NSMenuItem) { UserDefaults.standard.set(s.tag, forKey: Pref.corner) }
    @objc func pickDelay(_ s: NSMenuItem) { UserDefaults.standard.set(Self.delays[s.tag], forKey: Pref.delay) }
    @objc func pickZone(_ s: NSMenuItem) { UserDefaults.standard.set(Self.zones[s.tag], forKey: Pref.zone) }
    @objc func pickAnim(_ s: NSMenuItem) { UserDefaults.standard.set(Self.anims[s.tag], forKey: Pref.anim) }
    @objc func pickGlass(_ s: NSMenuItem) {
        UserDefaults.standard.set(s.tag, forKey: Pref.glass)
        lp.refreshBackground(for: currentScreen(), force: true)
    }
    @objc func pickWall(_ s: NSMenuItem) {
        UserDefaults.standard.set(s.tag == 0, forKey: Pref.wall)
        lp.refreshBackground(for: currentScreen(), force: true)
    }
    @objc func pickBlur(_ s: NSMenuItem) {
        UserDefaults.standard.set(s.tag, forKey: Pref.blur)
        lp.refreshBackground(for: currentScreen(), force: true)
    }
    func currentScreen() -> NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main!
    }
    @objc func toggleLogin() {
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        else { try? SMAppService.mainApp.register() }
    }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
