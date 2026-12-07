import AppKit
import MindDockCore
import SwiftUI

public struct EdgeDockView: View {
    public static let expandedWidth: CGFloat = 336

    @ObservedObject public var viewModel: DockViewModel
    public let onOpenQuickDrop: () -> Void
    public let onOpenRecall: () -> Void
    public let onOpenSettings: () -> Void
    public let onHideDock: () -> Void

    public init(
        viewModel: DockViewModel,
        onOpenQuickDrop: @escaping () -> Void = {},
        onOpenRecall: @escaping () -> Void = {},
        onOpenSettings: @escaping () -> Void = {},
        onHideDock: @escaping () -> Void = {}
    ) {
        self.viewModel = viewModel
        self.onOpenQuickDrop = onOpenQuickDrop
        self.onOpenRecall = onOpenRecall
        self.onOpenSettings = onOpenSettings
        self.onHideDock = onHideDock
    }

    private var accentColor: Color {
        viewModel.snapshot.lane == .work
            ? Color(red: 0.22, green: 0.74, blue: 0.97)
            : Color(red: 0.20, green: 0.83, blue: 0.60)
    }

    public var body: some View {
        if viewModel.isDockCollapsed {
            collapsedEdgePill
        } else {
            expandedDockPanel
        }
    }

    private var collapsedEdgePill: some View {
        HStack(spacing: 6) {
            Button {
                viewModel.setDockCollapsed(false)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: viewModel.snapshot.lane == .work ? "ferry.fill" : "leaf.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accentColor)

                    Text("\(viewModel.snapshot.berths.count)/\(DockEngine.maxBerths)")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)

                    Text("展开")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("展开 \(viewModel.snapshot.lane.dockTitle)")

            Divider()
                .frame(height: 14)

            Button(action: onOpenQuickDrop) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accentColor)
                    .frame(width: 20, height: 20)
                    .background(accentColor.opacity(0.16), in: Circle())
            }
            .buttonStyle(.plain)
            .help("打开快速闪投栏 (\(viewModel.quickDropShortcut.displaySymbol))")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .fixedSize()
        .background(
            Capsule(style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.96))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(accentColor.opacity(0.40), lineWidth: 1)
                )
        )
    }

    private var expandedDockPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerSection
            if let conflictHint = viewModel.activeShortcutConflictHint {
                shortcutConflictBanner(message: conflictHint)
            }
            berthsSection
            footerSection
        }
        .padding(14)
        .frame(width: Self.expandedWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
        )
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(0..<DockEngine.maxBerths, id: \.self) { index in
                        Circle()
                            .fill(index < viewModel.snapshot.berths.count ? accentColor : Color.secondary.opacity(0.25))
                            .frame(width: 7.5, height: 7.5)
                    }
                }

                Text("MindDock")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if viewModel.hasMobileBridgeConfigured {
                    Button {
                        viewModel.syncMobileBridgeInBackground(manual: true)
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .help("立即同步手机飞书")
                }

                Button(action: onOpenRecall) {
                    HStack(spacing: 2.5) {
                        Image(systemName: "sparkle.magnifyingglass")
                            .font(.system(size: 9.5))
                        Text("打捞")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("凭模糊印象从深海打捞过往事项")

                Button(action: onOpenQuickDrop) {
                    Text("+ 闪投")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(accentColor.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("打开快速闪投栏 (\(viewModel.quickDropShortcut.displaySymbol))")

                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help("设置与手机连接… (⌘,)")

                Button {
                    viewModel.setDockCollapsed(true)
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help("收起为侧边胶囊")

                Button(action: onHideDock) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help("隐藏边缘停靠台 (\(viewModel.toggleDockShortcut.displaySymbol))")
            }

            HStack(spacing: 6) {
                ForEach(Lane.allCases, id: \.self) { lane in
                    let isSelected = viewModel.snapshot.lane == lane
                    Button {
                        viewModel.selectLaneAtDesk(lane)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: lane == .work ? "desktopcomputer" : "figure.walk")
                                .font(.system(size: 10))
                            Text(lane.dockTitle)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? accentColor.opacity(0.20) : Color.secondary.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("在桌面本地查看\(lane.dockTitle)（不触发手机锁屏推送）")
                }
            }
        }
    }

    private func shortcutConflictBanner(message: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                    .padding(.top, 1)
                Text(message)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                Button {
                    viewModel.isShortcutConflictBannerDismissed = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("忽略此提示")
            }

            HStack(spacing: 6) {
                Button {
                    viewModel.switchQuickDropShortcut(.optionD)
                } label: {
                    Text("一键改用 ⌥D")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.switchQuickDropShortcut(.ctrlOptionSpace)
                } label: {
                    Text("改用 ⌃⌥Space")
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.orange.opacity(0.09))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.32), lineWidth: 1)
                )
        )
    }

    private var berthsSection: some View {
        VStack(spacing: 8) {
            ForEach(0..<DockEngine.maxBerths, id: \.self) { index in
                if index < viewModel.snapshot.berths.count {
                    let item = viewModel.snapshot.berths[index]
                    BerthSlotView(
                        item: item,
                        slotNumber: index + 1,
                        accentColor: accentColor,
                        onResolve: { viewModel.resolve(id: item.id) },
                        onFlipLane: { viewModel.flipLane(id: item.id) },
                        onSinkDeep: { viewModel.sinkToDeep(id: item.id) }
                    )
                } else {
                    EmptyBerthSlot(
                        slotNumber: index + 1,
                        accentColor: accentColor,
                        onOpenQuickDrop: onOpenQuickDrop
                    )
                }
            }
        }
    }

    private var footerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    if viewModel.snapshot.queuedCount > 0 {
                        viewModel.isQueueExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 2) {
                        Text("候补 \(viewModel.snapshot.queuedCount) 项")
                        if viewModel.snapshot.queuedCount > 0 {
                            Image(systemName: viewModel.isQueueExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                        }
                    }
                    .foregroundStyle(viewModel.snapshot.queuedCount > 0 ? Color.primary.opacity(0.8) : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(viewModel.snapshot.queuedCount > 0 ? "点击展开或收起候补队列" : "当前无候补事项")

                Text("·")
                    .foregroundStyle(.tertiary)

                Button {
                    viewModel.selectLaneAtDesk(viewModel.snapshot.lane.opposite)
                } label: {
                    Text("\(viewModel.snapshot.lane.opposite.displayTitle)后台 \(viewModel.snapshot.offstageCount) 项")
                        .underline(viewModel.snapshot.offstageCount > 0)
                }
                .buttonStyle(.plain)
                .help("切换到\(viewModel.snapshot.lane.opposite.dockTitle)")

                Spacer(minLength: 4)

                Text(viewModel.quickDropShortcut.displaySymbol)
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .help("全局闪投快捷键 \(viewModel.quickDropShortcut.displaySymbol)")

                Text("·")
                    .foregroundStyle(.tertiary)

                Button(action: onOpenRecall) {
                    Text("深海 \(viewModel.snapshot.deepCount) ↗")
                        .underline()
                }
                .buttonStyle(.plain)
                .help("打开深海打捞")
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)

            if viewModel.isQueueExpanded && !viewModel.queuedItems.isEmpty {
                QueuedItemsSection(
                    items: viewModel.queuedItems,
                    accentColor: accentColor,
                    onPromote: { id in viewModel.promoteQueuedItem(id: id) },
                    onResolve: { id in viewModel.resolve(id: id) }
                )
            }

            if let banner = viewModel.statusBanner {
                HStack(spacing: 6) {
                    Text(banner)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(accentColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 2)

                    if viewModel.canUndoLastAction {
                        Button {
                            viewModel.undoLastAction()
                        } label: {
                            Text("撤销")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(accentColor.opacity(0.16), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("撤销刚才的办结/沉底，恢复原泊位")
                    }

                    Button {
                        viewModel.dismissStatusBanner()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("关闭提示")
                }
                .padding(.top, 1)
            }
        }
        .padding(.top, 2)
    }
}

private struct QueuedItemsSection: View {
    let items: [DockItem]
    let accentColor: Color
    let onPromote: (String) -> Void
    let onResolve: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("候补队列（先进先出，可提前调入泊位）：")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(items) { item in
                        QueuedSlotItemView(
                            item: item,
                            accentColor: accentColor,
                            onPromote: { onPromote(item.id) },
                            onResolve: { onResolve(item.id) }
                        )
                    }
                }
            }
            .frame(maxHeight: 140)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.035))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                )
        )
    }
}

private struct QueuedSlotItemView: View {
    let item: DockItem
    let accentColor: Color
    let onPromote: () -> Void
    let onResolve: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(item.raw)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(item.raw)

            Button(action: onPromote) {
                Text("↑ 提前上台")
                    .font(.system(size: 9.5, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help("调入当前停靠台泊位（若已满则与泊位 #3 互换）")

            Button(action: onResolve) {
                Text("✓ 办结")
                    .font(.system(size: 9.5, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help("直接办结沉入深海")
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct BerthSlotView: View {
    let item: DockItem
    let slotNumber: Int
    let accentColor: Color
    let onResolve: () -> Void
    let onFlipLane: () -> Void
    let onSinkDeep: () -> Void

    @State private var isExpanded: Bool = false
    @State private var didCopyRecently: Bool = false

    private var hasLongOrMultilineContent: Bool {
        if item.raw.count > 44 || item.raw.contains("\n") {
            return true
        }
        if let prep = item.prep, item.prepState == .ready {
            if prep.count > 52 || prep.contains("\n") {
                return true
            }
        }
        return false
    }

    private func copyBerthText() {
        let pb = NSPasteboard.general
        pb.clearContents()
        let contentToCopy: String
        if item.prepState == .ready, let prep = item.prep, !prep.isEmpty {
            contentToCopy = "\(item.raw)\n\(prep)"
        } else {
            contentToCopy = item.raw
        }
        pb.setString(contentToCopy, forType: .string)
        didCopyRecently = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            didCopyRecently = false
        }
    }

    private var hasVeryTallExpandedContent: Bool {
        let rawLineCount = item.raw.components(separatedBy: .newlines).count
        return item.raw.count > 220 || rawLineCount > 8
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                if isExpanded {
                    if hasVeryTallExpandedContent {
                        ScrollView {
                            Text(item.raw)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 150)
                    } else {
                        Text(item.raw)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                } else {
                    Text(item.raw)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(item.raw)
                }

                if item.prepState == .ready, let prep = item.prep, !prep.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 9))
                            Text("AI 备料")
                                .font(.system(size: 9.5, weight: .semibold))
                            Spacer()
                            if hasLongOrMultilineContent || isExpanded {
                                Text(isExpanded ? "收起 ▴" : "展开全文 ▾")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(accentColor)

                        if isExpanded {
                            Text(prep)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(8)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        } else {
                            Text(prep)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                } else if item.prepState == .pending {
                    HStack(spacing: 5) {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 10))
                        Text("正在后台备料…")
                            .font(.system(size: 10.5))
                        Spacer()
                        if hasLongOrMultilineContent || isExpanded {
                            Text(isExpanded ? "收起 ▴" : "展开全文 ▾")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.tertiary)
                } else if hasLongOrMultilineContent || isExpanded {
                    HStack {
                        Spacer()
                        Text(isExpanded ? "收起 ▴" : "展开全文 ▾")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                isExpanded.toggle()
            }

            HStack(spacing: 5) {
                Text("泊位 #\(slotNumber)")
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .foregroundStyle(.tertiary)

                Button(action: copyBerthText) {
                    HStack(spacing: 2) {
                        Image(systemName: didCopyRecently ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9))
                        Text(didCopyRecently ? "已拷贝" : "拷贝")
                            .font(.system(size: 9.5))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help("拷贝泊位原文与备料内容")

                Spacer(minLength: 2)

                Button(action: onFlipLane) {
                    Text("⇄ 切到\(item.lane.opposite.displayTitle)")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("在工作与生活分道之间切换")

                Button(action: onSinkDeep) {
                    Text("↓ 沉底")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("无需待办，直接沉入深海留存")

                Button(action: onResolve) {
                    Text("✓ 办结")
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .help("办结释放泊位，并自动递补候补首项")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(accentColor.opacity(0.28), lineWidth: 1)
                )
        )
    }
}

private struct EmptyBerthSlot: View {
    let slotNumber: Int
    let accentColor: Color
    let onOpenQuickDrop: () -> Void

    @State private var isHovering: Bool = false

    var body: some View {
        Button(action: onOpenQuickDrop) {
            HStack {
                Text(isHovering
                     ? "泊位 #\(slotNumber) · 台面留白（点击 + 闪投）"
                     : "泊位 #\(slotNumber) · 台面留白")
                    .font(.system(size: 11.5))
                    .foregroundStyle(isHovering ? Color.secondary : Color(nsColor: .tertiaryLabelColor))
                Spacer()
                if isHovering {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(accentColor)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isHovering ? accentColor.opacity(0.05) : Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(isHovering ? accentColor.opacity(0.45) : Color.secondary.opacity(0.22))
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .help("点击打开闪投栏")
    }
}

public struct QuickDropBarView: View {
    @ObservedObject public var viewModel: DockViewModel
    @FocusState private var isInputFocused: Bool
    public let focusTrigger: Int
    public let onSubmitted: () -> Void
    public let onCancelled: () -> Void

    public init(
        viewModel: DockViewModel,
        focusTrigger: Int = 0,
        onSubmitted: @escaping () -> Void = {},
        onCancelled: @escaping () -> Void = {}
    ) {
        self.viewModel = viewModel
        self.focusTrigger = focusTrigger
        self.onSubmitted = onSubmitted
        self.onCancelled = onCancelled
    }

    private var isRecording: Bool {
        viewModel.voiceController.isRecording
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            modeHeaderBar

            if viewModel.quickBarMode == .drop {
                dropInputSection
                dropFooterBar
            } else {
                recallInputSection
                recallResultsSection
            }
        }
        .padding(16)
        .frame(width: 560)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.97))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            viewModel.quickBarMode == .drop ? Color.cyan.opacity(0.35) : Color.purple.opacity(0.38),
                            lineWidth: 1
                        )
                )
        )
        .onKeyPress(.tab) {
            if viewModel.quickBarMode == .drop {
                viewModel.cycleDropLaneChoice()
                return .handled
            }
            return .ignored
        }
        .onAppear {
            isInputFocused = true
        }
        .onChange(of: focusTrigger) { _, _ in
            isInputFocused = true
        }
    }

    private var modeHeaderBar: some View {
        HStack(spacing: 6) {
            ForEach(QuickBarMode.allCases, id: \.self) { mode in
                let selected = viewModel.quickBarMode == mode
                Button {
                    viewModel.setQuickBarMode(mode)
                    isInputFocused = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode == .drop ? "bolt.horizontal.fill" : "sparkle.magnifyingglass")
                            .font(.system(size: 10.5))
                        Text(mode.label)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(selected
                                  ? (mode == .drop ? Color.cyan.opacity(0.22) : Color.purple.opacity(0.22))
                                  : Color.secondary.opacity(0.10))
                    )
                }
                .buttonStyle(.plain)
            }

            if let voiceMessage = viewModel.voiceController.voiceStatusMessage {
                HStack(spacing: 4) {
                    Circle()
                        .fill(isRecording ? Color.red : Color.secondary)
                        .frame(width: 6, height: 6)
                    Text(voiceMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isRecording ? Color.red : Color.secondary)
                }
                .padding(.leading, 6)
            }

            Spacer()

            Button("收起 Esc") {
                viewModel.cancelQuickBarSession()
                onCancelled()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
        }
    }

    private var dropInputSection: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.toggleVoiceCapture()
            } label: {
                Image(systemName: isRecording ? "stop.circle.fill" : "mic.circle.fill")
                    .font(.system(size: 21))
                    .foregroundStyle(isRecording ? Color.red : Color.cyan)
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("m", modifiers: [.command])
            .accessibilityLabel(isRecording ? "停止语音录制" : "语音闪投")
            .help("点击开始/结束语音闪投 (⌘M)")

            speechLocaleSelector

            TextField("随手闪投一个念头，或按 ⌘M / 点击麦克风直接说…", text: $viewModel.draftText)
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .regular))
                .focused($isInputFocused)
                .onSubmit {
                    if viewModel.submitDraftDrop() {
                        onSubmitted()
                    }
                }

            Button {
                if viewModel.submitDraftDrop() {
                    onSubmitted()
                }
            } label: {
                Text("闪投 ↵")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.cyan.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
        }
    }

    private var speechLocaleSelector: some View {
        HStack(spacing: 2) {
            ForEach(SpeechLocale.allCases, id: \.self) { locale in
                let selected = viewModel.speechLocale == locale
                Button {
                    viewModel.setSpeechLocale(locale)
                } label: {
                    Text(locale.shortLabel)
                        .font(.system(size: 10, weight: selected ? .semibold : .regular))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(selected ? Color.cyan.opacity(0.24) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help("语音识别语言：\(locale.displayName)")
            }
        }
        .padding(2)
        .background(Color.secondary.opacity(0.10), in: Capsule())
    }

    private var dropFooterBar: some View {
        HStack(spacing: 8) {
            ForEach(DropLaneChoice.allCases, id: \.self) { choice in
                let active = viewModel.dropLaneChoice == choice
                Button {
                    viewModel.dropLaneChoice = choice
                } label: {
                    Text(choice.label)
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(active ? Color.cyan.opacity(0.22) : Color.secondary.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
            }

            Text("→ 归入\(viewModel.predictedLaneForDraft.dockTitle)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            Spacer()

            Text("🎤 点击或 ⌘M 说话 · ↵ 闪投 · ⇥ 切换分道")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
    }

    private var recallInputSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 17))
                .foregroundStyle(.purple)

            TextField("输入模糊印象或近义词，从深海打捞历史事项…", text: $viewModel.recallQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 15.5, weight: .regular))
                .focused($isInputFocused)
                .onSubmit {
                    Task { await viewModel.performRecall() }
                }

            Button {
                Task { await viewModel.performRecall() }
            } label: {
                Text(viewModel.isRecalling ? "打捞中…" : "打捞 ↵")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.purple.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isRecalling)
        }
    }

    private var recallResultsSection: some View {
        let isQueryBlank = viewModel.recallQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            if viewModel.recallResults.isEmpty {
                let emptyLabel: String = {
                    if viewModel.isRecalling {
                        return "正在按语境关联度从深海打捞…"
                    }
                    if viewModel.snapshot.deepCount == 0 {
                        return "深海暂无历史记录 — 办结或沉底的事项会自动保存在这里。"
                    }
                    return "暂无匹配的深海记录，输入模糊印象按 ↵ 即可打捞。"
                }()
                Text(emptyLabel)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                if isQueryBlank {
                    Text("最近沉入深海（可直接捞回，或输入模糊印象搜索）：")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(viewModel.recallResults) { item in
                            RecallHitItem(item: item) {
                                _ = viewModel.resurfaceFromRecall(id: item.id)
                            }
                        }
                    }
                }
                .frame(maxHeight: 210)
            }
        }
    }
}

private struct RecallHitItem: View {
    let item: DockItem
    let onResurface: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.raw)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if let prep = item.prep, !prep.isEmpty {
                    Text(prep)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            Text(item.lane.displayTitle)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.12), in: Capsule())

            Button(action: onResurface) {
                Text("↑ 捞回台面")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.purple)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.purple.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help("将这条深海记录重新捞回当前停靠台")
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.purple.opacity(0.22), lineWidth: 1)
                )
        )
    }
}
