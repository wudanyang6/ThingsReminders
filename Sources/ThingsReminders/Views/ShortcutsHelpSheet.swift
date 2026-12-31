import SwiftUI
import ThingsRemindersCore

struct ShortcutsHelpSheet: View {
    @Environment(\.dismiss) private var dismiss
    var globalQuickEntryShortcut: String = GlobalQuickEntryHotkey.controlOptionSpace.displayShortcut

    private struct ShortcutItem: Identifiable {
        let id = UUID()
        let action: String
        let keys: String
    }

    private struct ShortcutGroup: Identifiable {
        let id = UUID()
        let title: String
        let items: [ShortcutItem]
    }

    private var leftGroups: [ShortcutGroup] {
        [
            ShortcutGroup(title: "创建", items: [
                ShortcutItem(action: "新建待办事项", keys: "⌘ N"),
                ShortcutItem(action: "在当前位置新建待办", keys: "Space"),
                ShortcutItem(action: "从剪贴板按行新建待办", keys: "⌘ V"),
                ShortcutItem(action: "快速录入面板", keys: "⇧⌘ N / ⌃Space / ⌥Space"),
                ShortcutItem(action: "全局快速录入（任意应用）", keys: globalQuickEntryShortcut),
            ShortcutItem(action: "新建项目", keys: "⌥⌘ N"),
            ShortcutItem(action: "新建分区（提醒事项列表）", keys: "⇧⌥⌘ N"),
            ShortcutItem(action: "添加检查清单子项", keys: "⇧⌘ C"),
            ShortcutItem(action: "添加子待办事项", keys: "⌥⌘ C"),
        ]),
        ShortcutGroup(title: "编辑与选择", items: [
            ShortcutItem(action: "展开编辑选中项", keys: "Return"),
            ShortcutItem(action: "保存并收起卡片", keys: "⌘ Return"),
            ShortcutItem(action: "标记完成 / 重新打开", keys: "⌘ K"),
            ShortcutItem(action: "标记取消（或 ⌥ 点击复选框）", keys: "⌥⌘ K"),
            ShortcutItem(action: "复制一份待办", keys: "⌘ D"),
            ShortcutItem(action: "将待办转换为项目", keys: "⇧⌘ P"),
            ShortcutItem(action: "复制待办标题", keys: "⌘ C"),
            ShortcutItem(action: "将已复制项移动到当前列表", keys: "⌥⌘ V"),
            ShortcutItem(action: "删除选中项", keys: "⌘ ⌫ / ⌫"),
            ShortcutItem(action: "上移 / 下移排序", keys: "⌥⌘ ↑ / ⌥⌘ ↓"),
            ShortcutItem(action: "设置优先级（无 / 高 / 中 / 低）", keys: "⌃ 0 ~ ⌃ 3"),
            ShortcutItem(action: "全选当前视图", keys: "⌘ A"),
            ShortcutItem(action: "选中第一项 / 最后一项", keys: "⌥ ↑ / ⌥ ↓"),
            ShortcutItem(action: "向上 / 向下扩选", keys: "⇧ ↑ / ⇧ ↓"),
            ShortcutItem(action: "扩选至顶部 / 底部", keys: "⌥⇧ ↑ / ⌥⇧ ↓"),
            ShortcutItem(action: "真实多步撤销 / 重做", keys: "⌘ Z / ⇧⌘ Z"),
        ]),
        ShortcutGroup(title: "日期与排期", items: [
            ShortcutItem(action: "打开时间选择器", keys: "⌘ S"),
            ShortcutItem(action: "设置截止日期", keys: "⇧⌘ D"),
            ShortcutItem(action: "安排到今天", keys: "⌘ T"),
            ShortcutItem(action: "安排到今晚", keys: "⌘ E"),
            ShortcutItem(action: "移至随时（清除日期）", keys: "⌘ R"),
            ShortcutItem(action: "移至某天", keys: "⌘ O"),
            ShortcutItem(action: "延后 / 提前 1 天", keys: "⌃ ] / ⌃ ["),
            ShortcutItem(action: "延后 / 提前 1 周", keys: "⌃⇧ ] / ⌃⇧ ["),
            ShortcutItem(action: "设置重复规则", keys: "⇧⌘ R"),
            ]),
        ]
    }

    private let rightGroups: [ShortcutGroup] = [
        ShortcutGroup(title: "移动与标签", items: [
            ShortcutItem(action: "移动到其他列表", keys: "⇧⌘ M"),
            ShortcutItem(action: "编辑选中项标签", keys: "⇧⌘ T"),
            ShortcutItem(action: "打开标签管理", keys: "⌃⌘ T"),
            ShortcutItem(action: "清除标签筛选", keys: "⌃ Esc"),
            ShortcutItem(action: "多选（点选 / 范围）", keys: "⌘ 点击 / ⇧ 点击"),
        ]),
        ShortcutGroup(title: "导航与搜索", items: [
            ShortcutItem(action: "快速查找 / 任意处直接输入", keys: "⌘ F / 键入文字"),
            ShortcutItem(action: "跳转导航", keys: "⇧⌘ O"),
            ShortcutItem(action: "收件箱 ~ 日志簿", keys: "⌘ 1 ~ ⌘ 6"),
            ShortcutItem(action: "日历视图", keys: "⌘ 7"),
            ShortcutItem(action: "四象限", keys: "⌘ 8"),
            ShortcutItem(action: "日历前一天 / 后一天", keys: "← / →"),
            ShortcutItem(action: "日历上个月 / 下个月", keys: "⇧ ← / ⇧ →"),
            ShortcutItem(action: "显示所在列表", keys: "⌘ L"),
            ShortcutItem(action: "返回 / 前进视图", keys: "⌘ ← / ⌘ →"),
            ShortcutItem(action: "在侧栏中上下切换", keys: "⌃⌥⌘ ↑ / ↓"),
        ]),
        ShortcutGroup(title: "窗口与视图", items: [
            ShortcutItem(action: "新建窗口", keys: "⌃⌘ N"),
            ShortcutItem(action: "显示 / 隐藏边栏", keys: "⌘ /"),
            ShortcutItem(action: "显示 / 隐藏底部工具栏", keys: "⌥⌘ T"),
            ShortcutItem(action: "显示 / 隐藏已完成项", keys: "⇧⌘ E"),
            ShortcutItem(action: "同步 Apple 提醒事项", keys: "⌥⌘ R"),
            ShortcutItem(action: "快捷键一览", keys: "⇧⌘ /"),
        ]),
        ShortcutGroup(title: "Markdown 备注排版", items: [
            ShortcutItem(action: "加粗 / 斜体", keys: "⌘ B / ⌘ I"),
            ShortcutItem(action: "高亮 / 删除线", keys: "⇧⌘ U / ⌥⌘ U"),
            ShortcutItem(action: "行内代码 / 链接", keys: "⇧⌘ J / ⇧⌘ K"),
            ShortcutItem(action: "引用 / 无序列表 / 任务清单", keys: "⌘ ' / ⇧⌘ L / ⌃⌘ L"),
            ShortcutItem(action: "标题 H1 / H2", keys: "⌃⌘ 1 / ⌃⌘ 2"),
            ShortcutItem(action: "增加 / 减少缩进", keys: "⌘ ] / ⌘ ["),
        ]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "keyboard")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ThingsTheme.accentBlue)
                Text("ThingsReminders 快捷键一览")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Text("按 Esc 关闭")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            Divider()

            ScrollView {
                HStack(alignment: .top, spacing: 26) {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(leftGroups) { group in
                            groupView(group)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(rightGroups) { group in
                            groupView(group)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 4)
                .appScrollBarStyle(.slimOverlay)
            }
            .frame(maxHeight: 540)

            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.borderedProminent)
                    .tint(ThingsTheme.accentBlue)
            }
        }
        .padding(22)
        .frame(width: 740)
    }

    private func groupView(_ group: ShortcutGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(group.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            ForEach(group.items) { item in
                HStack(spacing: 8) {
                    Text(item.action)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text(item.keys)
                        .font(.system(size: 10.5, weight: .medium).monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.secondary.opacity(0.10))
                        )
                }
            }
        }
    }
}
