import Foundation
import Testing
@testable import CalmBar

@Suite("菜单栏项目所属 App 容器")
struct MenuBarContainerTests {

    @Test("外层 App 自身就是容器")
    func resolvesTopLevelApp() {
        let url = URL(fileURLWithPath: "/Applications/WeChat.app")
        #expect(MenuBarItemInventory.containerPath(for: url) == "/Applications/WeChat.app")
    }

    @Test("内嵌 helper 归到外层 App")
    func resolvesHelperToOuterApp() {
        let url = URL(fileURLWithPath: "/Applications/Lark.app/Contents/Frameworks/Lark Framework.framework/Versions/1/Helpers/Lark Helper.app")
        #expect(MenuBarItemInventory.containerPath(for: url) == "/Applications/Lark.app")
    }

    @Test("可执行文件归到所属 App")
    func resolvesExecutable() {
        let url = URL(fileURLWithPath: "/Applications/v2rayN.app/Contents/MacOS/v2rayN")
        #expect(MenuBarItemInventory.containerPath(for: url) == "/Applications/v2rayN.app")
    }

    @Test("不是 App 的路径没有容器")
    func returnsNilWithoutApp() {
        let url = URL(fileURLWithPath: "/usr/libexec/sharingd")
        #expect(MenuBarItemInventory.containerPath(for: url) == nil)
    }
}
