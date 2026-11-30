import CoreGraphics
import Testing
@testable import CalmBar

@Suite("macOS 27 白名单收纳分区")
struct MenuBarVisibleSectionTests {

    private func item(_ x: CGFloat, _ width: CGFloat = 20, readable: Bool = true,
                      bundle: String? = "dev.app", container: String? = nil) -> MenuBarObservedItem {
        MenuBarObservedItem(bundleIdentifier: bundle,
                            containerPath: container ?? bundle.map { "/Applications/\($0).app" },
                            frame: CGRect(x: x, y: 0, width: width, height: 30),
                            isReadable: readable)
    }

    @Test("分隔符右侧的项目保持可见，左侧的收起")
    func splitsAtSeparator() {
        let items = [
            item(100, bundle: "left.app"),
            item(400, bundle: "right.app")
        ]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(items: items, separatorMaxX: 300, isLeftToRight: true)
        #expect(allowed == ["right.app"])
    }

    @Test("从右往左排版时可见区在分隔符左边")
    func handlesRightToLeft() {
        let items = [
            item(100, bundle: "left.app"),
            item(400, bundle: "right.app")
        ]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(items: items, separatorMaxX: 300, isLeftToRight: false)
        #expect(allowed == ["left.app"])
    }

    @Test("读不到位置的项目保持可见，避免误收起")
    func keepsUnreadableItems() {
        let items = [
            item(100, readable: false, bundle: "timeout.app"),
            item(100, bundle: "hidden.app")
        ]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(items: items, separatorMaxX: 300, isLeftToRight: true)
        #expect(allowed == ["timeout.app"])
    }

    @Test("同 bundle 有可读项时以可读项为准，不因另一个进程超时放行")
    func readableItemWinsOverUnreadableSibling() {
        let items = [
            item(100, readable: false, bundle: "com.electron.lark"),
            item(120, bundle: "com.electron.lark")
        ]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(items: items, separatorMaxX: 300, isLeftToRight: true)
        #expect(allowed.isEmpty)
    }

    @Test("同一 App 的图标由 helper 暴露时，主进程不可读也不能放行整个 App")
    func groupsByAppContainer() {
        // 复现飞书：主进程读不到，图标实际由 helper 暴露且位于分隔符左侧。
        let larkApp = "/Applications/Lark.app"
        let items = [
            MenuBarObservedItem(bundleIdentifier: "com.electron.lark", containerPath: larkApp,
                                frame: .zero, isReadable: false),
            MenuBarObservedItem(bundleIdentifier: "com.electron.lark.helper", containerPath: larkApp,
                                frame: CGRect(x: 1153, y: 0, width: 20, height: 30), isReadable: true)
        ]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(items: items, separatorMaxX: 1300, isLeftToRight: true)
        #expect(allowed.isEmpty)
    }

    @Test("同一个 App 的图标在可见区时，容器内所有 bundle 一起保留")
    func keepsWholeAppContainer() {
        let larkApp = "/Applications/Lark.app"
        let items = [
            MenuBarObservedItem(bundleIdentifier: "com.electron.lark", containerPath: larkApp,
                                frame: .zero, isReadable: false),
            MenuBarObservedItem(bundleIdentifier: "com.electron.lark.helper", containerPath: larkApp,
                                frame: CGRect(x: 1400, y: 0, width: 20, height: 30), isReadable: true)
        ]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(items: items, separatorMaxX: 1300, isLeftToRight: true)
        #expect(allowed == ["com.electron.lark", "com.electron.lark.helper"])
    }

    @Test("同 bundle 可读项在可见区时保留")
    func readableVisibleItemKeepsBundle() {
        let items = [
            item(100, readable: false, bundle: "com.electron.lark"),
            item(400, bundle: "com.electron.lark")
        ]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(items: items, separatorMaxX: 300, isLeftToRight: true)
        #expect(allowed == ["com.electron.lark"])
    }

    @Test("分隔符边缘的布局误差不改变结果")
    func absorbsTolerance() {
        let items = [item(296, bundle: "edge.app")]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(items: items, separatorMaxX: 300, isLeftToRight: true)
        #expect(allowed == ["edge.app"])
    }

    @Test("自身始终保留，结果去重有序")
    func alwaysAllowsOwnBundle() {
        let items = [item(400, bundle: "right.app"), item(420, bundle: "right.app")]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(
            items: items,
            separatorMaxX: 300,
            isLeftToRight: true,
            alwaysAllowed: ["com.chaoeng.CalmBar"]
        )
        #expect(allowed == ["com.chaoeng.CalmBar", "right.app"])
    }

    @Test("同一个 App 只要有一个项目在可见区就保留")
    func keepsAppWithAnyVisibleItem() {
        let items = [
            item(100, bundle: "multi.app"),
            item(400, bundle: "multi.app")
        ]
        let allowed = MenuBarVisibleSection.allowedBundleIdentifiers(items: items, separatorMaxX: 300, isLeftToRight: true)
        #expect(allowed == ["multi.app"])
    }
}
