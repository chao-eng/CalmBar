import CoreGraphics

/// macOS 27 白名单收纳时，决定哪些 App 的菜单栏项目留在可见区。
///
/// 收纳边界沿用用户已经熟悉的 `/` 分隔符：分隔符右侧（朝向时钟一侧）保持可见，
/// 左侧收起来。计算与 AppKit 解耦，便于单元测试。
///
/// 系统按 App 归组决定图标是否显示，所以这里也按 App 容器归组而不是按 bundle id：
/// 同一个 App 的图标可能只由某个 helper 进程暴露（飞书就是这样），主进程读不到项目。
enum MenuBarVisibleSection {
    /// 判断一个项目是否落在分隔符右侧的可见区。
    /// - Parameters:
    ///   - item: 项目在菜单栏上的位置（AppKit 窗口坐标）。
    ///   - separatorMaxX: 分隔符窗口的右边界。
    ///   - isLeftToRight: 系统界面方向。
    ///   - tolerance: 吸收布局误差的余量。
    static func isVisible(item: CGRect,
                          separatorMaxX: CGFloat,
                          isLeftToRight: Bool,
                          tolerance: CGFloat = 4) -> Bool {
        if isLeftToRight {
            return item.minX >= separatorMaxX - tolerance
        }
        // 从右往左排版时，可见区在分隔符左侧。
        return item.maxX <= separatorMaxX + tolerance
    }

    /// 汇总可见区里的 App。
    ///
    /// 按 App 容器归组：只要容器里有任何一项可读，就按可读项判断，
    /// 再看这个 App 的全部 bundle id 一起保留或一起收起。
    /// 容器内所有项目都读不到时才保守放行：拿不准就继续显示，比误收起来安全。
    ///
    /// - Returns: 运行期需要允许显示菜单栏项目的 bundle id 列表（已排序去重）。
    static func allowedBundleIdentifiers(items: [MenuBarObservedItem],
                                         separatorMaxX: CGFloat,
                                         isLeftToRight: Bool,
                                         alwaysAllowed: [String] = []) -> [String] {
        // 归组键：优先用 App 容器，退化为 bundle id。
        func groupKey(_ item: MenuBarObservedItem) -> String? {
            item.containerPath ?? item.bundleIdentifier
        }

        var bundlesByGroup: [String: Set<String>] = [:]
        var groupHasVisibleItem: [String: Bool] = [:]
        var groupHasReadableItem: [String: Bool] = [:]

        for item in items {
            guard let key = groupKey(item) else { continue }
            if let bundle = item.bundleIdentifier {
                bundlesByGroup[key, default: []].insert(bundle)
            }
            guard item.isReadable else { continue }
            groupHasReadableItem[key] = true
            let visible = isVisible(item: item.frame,
                                    separatorMaxX: separatorMaxX,
                                    isLeftToRight: isLeftToRight)
            groupHasVisibleItem[key] = (groupHasVisibleItem[key] ?? false) || visible
        }

        var allowed = Set(alwaysAllowed)
        for (key, bundles) in bundlesByGroup {
            // 读不到任何位置，或有一项在可见区，整个 App 保持可见。
            let keepsVisible = groupHasReadableItem[key] != true || groupHasVisibleItem[key] == true
            if keepsVisible {
                allowed.formUnion(bundles)
            }
        }
        return allowed.sorted()
    }

    /// 判断 App 是否安装在系统认可的目录里。
    ///
    /// macOS 27 的白名单会连名单里的 App 一起隐藏，只要它不在 Applications 目录运行。
    /// 收纳箭头本身也是状态项，被隐藏后用户就点不到展开按钮了，所以要提前排除这种安装位置。
    static func isInstalledPath(_ path: String,
                                applicationFolders: [String],
                                systemPrefixes: [String] = ["/System", "/usr", "/Library/Apple"]) -> Bool {
        if systemPrefixes.contains(where: { path.hasPrefix($0 + "/") }) { return true }
        return applicationFolders.contains { folder in
            let trimmed = folder.hasSuffix("/") ? String(folder.dropLast()) : folder
            return path.hasPrefix(trimmed + "/")
        }
    }
}
