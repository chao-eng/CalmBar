import CoreGraphics
import Testing
@testable import CalmBar

@Suite("macOS 27 白名单收纳可用性")
struct MenuBarVisibilityAvailabilityTests {

    @Test("Applications 目录内的路径判定为已安装")
    func acceptsApplicationsFolder() {
        #expect(MenuBarVisibleSection.isInstalledPath("/Applications/CalmBar.app", applicationFolders: ["/Applications"]))
    }

    @Test("系统目录同样视为可用")
    func acceptsSystemPaths() {
        #expect(MenuBarVisibleSection.isInstalledPath("/System/Library/CoreServices/Thing.app", applicationFolders: ["/Applications"]))
        #expect(MenuBarVisibleSection.isInstalledPath("/usr/libexec/Thing.app", applicationFolders: ["/Applications"]))
    }

    @Test("从构建目录直接运行不算已安装")
    func rejectsBuildFolder() {
        #expect(!MenuBarVisibleSection.isInstalledPath("/Users/me/Documents/UGit/CalmBar/app/build/CalmBar.app",
                                                       applicationFolders: ["/Applications"]))
    }

    @Test("只认目录前缀，不看同名前缀")
    func matchesFolderBoundary() {
        #expect(!MenuBarVisibleSection.isInstalledPath("/ApplicationsBackup/CalmBar.app", applicationFolders: ["/Applications"]))
    }
}
