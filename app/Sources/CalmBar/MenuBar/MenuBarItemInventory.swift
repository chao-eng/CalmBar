import AppKit
import ApplicationServices

/// 一条其它 App 的菜单栏项目。
///
/// frame 取自辅助功能（AX）的屏幕坐标（左上原点）；x 轴与 AppKit 窗口坐标一致，
/// 可以直接和分隔符的 window.frame 比较，不需要翻转 y。
struct MenuBarObservedItem: Equatable {
    let bundleIdentifier: String?
    /// 进程所属的最外层 App 容器（如 `/Applications/Lark.app`）。
    ///
    /// 同一个 App 的图标可能由不同进程暴露：飞书的图标属于 `com.electron.lark.helper`，
    /// 而主进程 `com.electron.lark` 根本读不到菜单栏项目。系统按 App 归组决定图标
    /// 是否显示，所以判断可见性也必须按容器归组，否则会出现「helper 判定为收起、
    /// 主进程因不可读被放行，图标仍然显示」的情况。
    let containerPath: String?
    let frame: CGRect
    /// 该 App 是否在超时内响应了辅助功能读取。读不到的项目一律保持可见，
    /// 不能因为一次超时就把它收起来。
    let isReadable: Bool
}

/// 读取其它 App 的菜单栏项目位置，供 macOS 27 的白名单收纳判断「分隔符左侧」。
///
/// 只走公开的辅助功能 API；需要已授予辅助功能权限，否则返回空快照，
/// 调用方应回退到旧的分隔符撑宽方案。
enum MenuBarItemInventory {
    private static let messagingTimeout: Float = 0.35
    private static let retryTimeout: Float = 1.0

    /// 后台并发读取，避免阻塞主线程（每个 App 都是一次独立的 IPC）。
    static func snapshot() async -> [MenuBarObservedItem] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: read())
            }
        }
    }

    static func read() -> [MenuBarObservedItem] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            app.processIdentifier != ownPID && mayOwnMenuBarItems(app)
        }
        guard !apps.isEmpty else { return [] }

        var results = [[MenuBarObservedItem]?](repeating: nil, count: apps.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { index in
            let app = apps[index]
            // 被并发读取拖慢的 App 单独再读一次，宁可慢一点也不要误判。
            let items = read(app, timeout: messagingTimeout) ?? read(app, timeout: retryTimeout)
            lock.lock()
            results[index] = items
            lock.unlock()
        }

        return results.enumerated().flatMap { index, items in
            if let items, !items.isEmpty { return items }
            // 读不到任何项目：记一条不可读记录，交给上层按容器归组决定。
            guard let bundle = apps[index].bundleIdentifier else { return [] }
            return [MenuBarObservedItem(bundleIdentifier: bundle,
                                        containerPath: Self.containerPath(of: apps[index]),
                                        frame: .zero,
                                        isReadable: false)]
        }
    }

    /// 与 Hidden Bar / Ice 的做法一致：只跳过 XPC 服务与扩展，它们数量多且不会有菜单栏项目。
    private static func mayOwnMenuBarItems(_ app: NSRunningApplication) -> Bool {
        guard let url = app.bundleURL else { return app.bundleIdentifier == nil }
        return !["xpc", "appex"].contains(url.pathExtension)
    }

    /// 进程所属最外层 App 容器路径。
    ///
    /// helper 位于 `Lark.app/Contents/Frameworks/.../Lark Helper.app`，需要向上找到
    /// 第一个以 `.app` 结尾且不在 `Contents/` 内的容器，才能和主进程归到同一组。
    static func containerPath(of app: NSRunningApplication) -> String? {
        containerPath(for: app.bundleURL)
    }

    static func containerPath(for bundleURL: URL?) -> String? {
        guard var url = bundleURL?.standardizedFileURL else { return nil }
        // 从最内层往外走，跳过 `Contents/` 里的内嵌组件（helper、内嵌 framework 里的 app）。
        // 收集全部候选，取最外层那个作为 App 容器。
        var outermost: URL?
        while url.path != "/" {
            if url.pathExtension == "app",
               url.deletingLastPathComponent().lastPathComponent != "Contents" {
                outermost = url
            }
            url = url.deletingLastPathComponent()
        }
        return outermost?.path
    }

    private static func read(_ app: NSRunningApplication, timeout: Float) -> [MenuBarObservedItem]? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, timeout)

        var extras: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXExtrasMenuBarAttribute as CFString, &extras) == .success,
              let bar = extras else {
            return nil
        }

        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children) == .success,
              let items = children as? [AXUIElement] else {
            return nil
        }

        let frames = items.compactMap(frame(of:))
        guard !frames.isEmpty else { return nil }

        let container = containerPath(of: app)
        return frames.map {
            MenuBarObservedItem(bundleIdentifier: app.bundleIdentifier,
                                containerPath: container,
                                frame: $0,
                                isReadable: true)
        }
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size else {
            return nil
        }
        var point = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &point)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        guard extent.width > 0, extent.height > 0 else { return nil }
        return CGRect(origin: point, size: extent)
    }
}
