import AppKit
import Foundation

/// macOS 27 菜单栏可见性限制（allow-list）。
///
/// macOS 27 把整条菜单栏合成为系统绘制的一个窗口，旧版「把分隔符撑宽、
/// 把图标挤到屏幕外」的做法会被系统识别为空间不足，转而弹出自带的 « 溢出按钮，
/// 于是只切换箭头、图标并不真正收起。27 因此改用系统自己的白名单机制：
/// 只允许列出的 App 显示菜单栏项目，其余图标由系统真正收走 —— 也就不会再出现 «。
///
/// 该能力来自系统私有框架 `MenuBarClientCore` 的评估模式（allow-list）接口。
/// 运行时用字符串解析，框架改名或移除时直接判定为不可用，让上层退回旧方案，
/// 不会因为找不到符号而崩溃。
@MainActor
final class MenuBarVisibilityRestriction {
    /// 限制生效期间保留的系统项目（Wi-Fi、电池、时钟等）。
    /// 系统项目按序号寻址，保留全部序号等于保留全部系统图标。
    private static let allowedSystemItemSlots = Array(0..<64)

    private static let frameworkPath = "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore"
    private static let configurationClassName = "MBAssessmentModeConfiguration"
    private static let assertionClassName = "MBAssessmentModeAssertion"

    private let configurationClass: AnyClass
    private let assertionClass: AnyClass
    private let initSelector: Selector
    private let activateSelector: Selector
    private let invalidateSelector: Selector

    private var activeAssertion: AnyObject?

    /// 私有接口是否可用。只探测一次，结果缓存。
    static let shared: MenuBarVisibilityRestriction? = MenuBarVisibilityRestriction()

    private init?() {
        guard dlopen(Self.frameworkPath, RTLD_NOW | RTLD_LOCAL) != nil else {
            let reason = dlerror().map { String(cString: $0) } ?? "unknown"
            NSLog("[MenuBarOrganizer] MenuBarClientCore 加载失败：%@", reason)
            return nil
        }
        guard let configuration = NSClassFromString(Self.configurationClassName),
              let assertion = NSClassFromString(Self.assertionClassName) else {
            NSLog("[MenuBarOrganizer] MenuBarClientCore 类缺失")
            return nil
        }

        let initSelector = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
        let activateSelector = NSSelectorFromString("activateWithConfiguration:completionHandler:")
        let invalidateSelector = NSSelectorFromString("invalidate")

        guard configuration.instancesRespond(to: initSelector),
              assertion.instancesRespond(to: activateSelector),
              assertion.instancesRespond(to: invalidateSelector),
              let initImplementation = class_getMethodImplementation(configuration, initSelector),
              let activateImplementation = class_getMethodImplementation(assertion, activateSelector),
              let invalidateImplementation = class_getMethodImplementation(assertion, invalidateSelector) else {
            return nil
        }

        self.configurationClass = configuration
        self.assertionClass = assertion
        self.initSelector = initSelector
        self.activateSelector = activateSelector
        self.invalidateSelector = invalidateSelector
        self.initImplementation = initImplementation
        self.activateImplementation = activateImplementation
        self.invalidateImplementation = invalidateImplementation
    }

    private let initImplementation: IMP
    private let activateImplementation: IMP
    private let invalidateImplementation: IMP

    /// 只让列出的 App 显示菜单栏项目；系统项目全部保留。
    /// 返回 false 表示系统拒绝，调用方应恢复展开，不要留下「已收纳」的假状态。
    func apply(allowedBundleIdentifiers: [String]) async -> Bool {
        guard let configuration = makeConfiguration(allowedBundleIdentifiers: allowedBundleIdentifiers) else {
            return false
        }

        typealias ActivateFunction = @convention(c) (AnyObject, Selector, AnyObject, @convention(block) (NSError?) -> Void) -> Void
        let activate = unsafeBitCast(activateImplementation, to: ActivateFunction.self)
        let assertion: AnyObject = assertionClass.alloc()
        let previous = activeAssertion

        let accepted: Bool = await withCheckedContinuation { continuation in
            let completion: @convention(block) (NSError?) -> Void = { error in
                if let error {
                    NSLog("[MenuBarOrganizer] macOS 27 白名单收纳被拒绝：%@", error.localizedDescription)
                }
                continuation.resume(returning: error == nil)
            }
            activate(assertion, activateSelector, configuration, completion)
        }

        guard accepted else {
            invalidate(assertion)
            return false
        }

        activeAssertion = assertion
        // 新限制先生效再释放旧的，切换过程不会闪出全部图标。
        if let previous, previous !== assertion {
            invalidate(previous)
        }
        return true
    }

    /// 解除限制，交给系统恢复全部图标。
    func release() {
        guard let assertion = activeAssertion else { return }
        activeAssertion = nil
        invalidate(assertion)
    }

    private func makeConfiguration(allowedBundleIdentifiers: [String]) -> AnyObject? {
        typealias InitFunction = @convention(c) (AnyObject, Selector, NSArray, NSArray) -> AnyObject
        let initialize = unsafeBitCast(initImplementation, to: InitFunction.self)
        let systemItems = Self.allowedSystemItemSlots.map { NSNumber(value: $0) } as NSArray
        return initialize(configurationClass.alloc(), initSelector, systemItems, allowedBundleIdentifiers as NSArray)
    }

    private func invalidate(_ assertion: AnyObject?) {
        guard let assertion else { return }
        typealias InvalidateFunction = @convention(c) (AnyObject, Selector) -> Void
        let invalidate = unsafeBitCast(invalidateImplementation, to: InvalidateFunction.self)
        invalidate(assertion, invalidateSelector)
    }
}
