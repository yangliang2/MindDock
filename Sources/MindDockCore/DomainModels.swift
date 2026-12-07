import Foundation

public enum Lane: String, Codable, CaseIterable, Sendable, Equatable {
    case work
    case life

    public var opposite: Lane {
        self == .work ? .life : .work
    }

    public var displayTitle: String {
        switch self {
        case .work: return "工作"
        case .life: return "生活"
        }
    }

    public var dockTitle: String {
        switch self {
        case .work: return "工作停靠台"
        case .life: return "生活停靠台"
        }
    }
}

public enum ItemStatus: String, Codable, Sendable, Equatable {
    case docked
    case queued
    case deep
}

public enum PrepState: String, Codable, Sendable, Equatable {
    case pending
    case ready
    case skipped
}

public enum SpeechLocale: String, Codable, CaseIterable, Sendable, Equatable {
    case zhCN = "zh-CN"
    case enUS = "en-US"

    public var shortLabel: String {
        switch self {
        case .zhCN: return "中"
        case .enUS: return "EN"
        }
    }

    public var displayName: String {
        switch self {
        case .zhCN: return "中文 (zh-CN)"
        case .enUS: return "English (en-US)"
        }
    }

    public var fallbackLocale: SpeechLocale {
        self == .zhCN ? .enUS : .zhCN
    }
}

public enum QuickDropShortcutPreset: String, Codable, CaseIterable, Sendable, Equatable {
    case optionSpace = "option_space"
    case ctrlOptionSpace = "ctrl_option_space"
    case optionD = "option_d"
    case cmdShiftSpace = "cmd_shift_space"

    public var displaySymbol: String {
        switch self {
        case .optionSpace: return "⌥Space"
        case .ctrlOptionSpace: return "⌃⌥Space"
        case .optionD: return "⌥D"
        case .cmdShiftSpace: return "⌘⇧Space"
        }
    }

    public var pickerTitle: String {
        switch self {
        case .optionSpace: return "⌥Space（默认）"
        case .ctrlOptionSpace: return "⌃⌥Space（防冲突）"
        case .optionD: return "⌥D（单手极速）"
        case .cmdShiftSpace: return "⌘⇧Space"
        }
    }

    public var carbonKeyCode: UInt32 {
        switch self {
        case .optionSpace, .ctrlOptionSpace, .cmdShiftSpace:
            return 49 // kVK_Space
        case .optionD:
            return 2  // kVK_ANSI_D
        }
    }

    public var carbonModifiers: UInt32 {
        switch self {
        case .optionSpace, .optionD:
            return 0x0800 // optionKey
        case .ctrlOptionSpace:
            return 0x1800 // controlKey | optionKey
        case .cmdShiftSpace:
            return 0x0300 // cmdKey | shiftKey
        }
    }
}

public enum ToggleDockShortcutPreset: String, Codable, CaseIterable, Sendable, Equatable {
    case optionShiftSpace = "option_shift_space"
    case ctrlOptionShiftSpace = "ctrl_option_shift_space"
    case optionShiftD = "option_shift_d"

    public var displaySymbol: String {
        switch self {
        case .optionShiftSpace: return "⌥⇧Space"
        case .ctrlOptionShiftSpace: return "⌃⌥⇧Space"
        case .optionShiftD: return "⌥⇧D"
        }
    }

    public var pickerTitle: String {
        switch self {
        case .optionShiftSpace: return "⌥⇧Space（默认）"
        case .ctrlOptionShiftSpace: return "⌃⌥⇧Space"
        case .optionShiftD: return "⌥⇧D"
        }
    }

    public var carbonKeyCode: UInt32 {
        switch self {
        case .optionShiftSpace, .ctrlOptionShiftSpace:
            return 49 // kVK_Space
        case .optionShiftD:
            return 2  // kVK_ANSI_D
        }
    }

    public var carbonModifiers: UInt32 {
        switch self {
        case .optionShiftSpace, .optionShiftD:
            return 0x0A00 // optionKey | shiftKey
        case .ctrlOptionShiftSpace:
            return 0x1A00 // controlKey | optionKey | shiftKey
        }
    }
}

public struct HotKeyRegistrationReport: Sendable, Equatable {
    public static let knownOptionSpaceConflictBundleIDs: Set<String> = [
        "com.openai.chat",
        "com.raycast.macos",
        "com.runningwithcrayons.Alfred"
    ]

    public let quickDropShortcut: QuickDropShortcutPreset
    public let toggleDockShortcut: ToggleDockShortcutPreset
    public let quickDropStatus: Int32
    public let toggleDockStatus: Int32
    public let conflictingAppBundleIDs: [String]

    public init(
        quickDropShortcut: QuickDropShortcutPreset = .optionSpace,
        toggleDockShortcut: ToggleDockShortcutPreset = .optionShiftSpace,
        quickDropStatus: Int32 = 0,
        toggleDockStatus: Int32 = 0,
        runningBundleIDs: Set<String> = []
    ) {
        self.quickDropShortcut = quickDropShortcut
        self.toggleDockShortcut = toggleDockShortcut
        self.quickDropStatus = quickDropStatus
        self.toggleDockStatus = toggleDockStatus
        if quickDropShortcut == .optionSpace {
            self.conflictingAppBundleIDs = Self.knownOptionSpaceConflictBundleIDs
                .intersection(runningBundleIDs)
                .sorted()
        } else {
            self.conflictingAppBundleIDs = []
        }
    }

    public var isQuickDropRegistered: Bool {
        quickDropStatus == 0
    }

    public var isToggleDockRegistered: Bool {
        toggleDockStatus == 0
    }

    public var hasQuickDropConflictOrWarning: Bool {
        quickDropStatus != 0 || !conflictingAppBundleIDs.isEmpty
    }

    public var conflictHintMessage: String? {
        if quickDropStatus != 0 {
            return "快捷键 \(quickDropShortcut.displaySymbol) 已被系统或其他应用占用"
        }
        if quickDropShortcut == .optionSpace && !conflictingAppBundleIDs.isEmpty {
            return "检测到 ⌥Space 可能与 ChatGPT/启动器冲突"
        }
        return nil
    }
}

public struct DockItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let raw: String
    public let lane: Lane
    public let status: ItemStatus
    public let prep: String?
    public let prepState: PrepState
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String,
        raw: String,
        lane: Lane,
        status: ItemStatus,
        prep: String? = nil,
        prepState: PrepState = .pending,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.raw = raw
        self.lane = lane
        self.status = status
        self.prep = prep
        self.prepState = prepState
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct DockSnapshot: Sendable, Equatable {
    public let activeLane: Lane
    public let lane: Lane
    public let berths: [DockItem]
    public let queuedCount: Int
    public let offstageCount: Int
    public let deepCount: Int

    public init(
        activeLane: Lane,
        lane: Lane,
        berths: [DockItem],
        queuedCount: Int,
        offstageCount: Int,
        deepCount: Int
    ) {
        self.activeLane = activeLane
        self.lane = lane
        self.berths = berths
        self.queuedCount = queuedCount
        self.offstageCount = offstageCount
        self.deepCount = deepCount
    }
}

public struct ResolveResult: Sendable, Equatable {
    public let sunkItem: DockItem
    public let promotedItem: DockItem?

    public init(sunkItem: DockItem, promotedItem: DockItem?) {
        self.sunkItem = sunkItem
        self.promotedItem = promotedItem
    }
}

public enum ReclassifyTarget: Sendable, Equatable {
    case lane(Lane)
    case flipLane
    case deep
}

public enum DockError: Error, Sendable, Equatable {
    case emptyDrop
    case itemNotFound(String)
    case storageFailure(String)
}

public enum PanelGeometryCalculator {
    public static func topAnchoredFrame(
        proposedFrame: CGRect,
        previousFrame: CGRect,
        visibleFrame: CGRect?,
        bottomMargin: CGFloat = 20
    ) -> CGRect {
        let targetMaxY = previousFrame.maxY
        var adjustedOriginY = targetMaxY - proposedFrame.height
        if let visibleFrame {
            let minAllowedY = visibleFrame.minY + bottomMargin
            let maxAllowedY = max(minAllowedY, visibleFrame.maxY - proposedFrame.height)
            adjustedOriginY = min(max(adjustedOriginY, minAllowedY), maxAllowedY)
        }
        return CGRect(
            x: proposedFrame.origin.x,
            y: adjustedOriginY,
            width: proposedFrame.width,
            height: proposedFrame.height
        )
    }

    public static func clampedOrigin(
        savedOrigin: CGPoint,
        panelSize: CGSize,
        visibleFrames: [CGRect],
        margin: CGFloat = 10
    ) -> CGPoint {
        guard !visibleFrames.isEmpty else { return savedOrigin }
        let candidateRect = CGRect(origin: savedOrigin, size: panelSize)

        // Pick the screen with largest intersection, or closest center if off-screen
        let targetScreen: CGRect = visibleFrames.max { lhs, rhs in
            let lArea = lhs.intersection(candidateRect).width * lhs.intersection(candidateRect).height
            let rArea = rhs.intersection(candidateRect).width * rhs.intersection(candidateRect).height
            if abs(lArea - rArea) > 1 {
                return lArea < rArea
            }
            let lDist = hypot(lhs.midX - candidateRect.midX, lhs.midY - candidateRect.midY)
            let rDist = hypot(rhs.midX - candidateRect.midX, rhs.midY - candidateRect.midY)
            return lDist > rDist
        } ?? visibleFrames[0]

        let minX = targetScreen.minX + margin
        let maxX = max(minX, targetScreen.maxX - panelSize.width - margin)
        let minY = targetScreen.minY + margin
        let maxY = max(minY, targetScreen.maxY - panelSize.height - margin)

        return CGPoint(
            x: min(max(savedOrigin.x, minX), maxX),
            y: min(max(savedOrigin.y, minY), maxY)
        )
    }

    public static func collapsedPillFrame(
        fromExpandedFrame expandedFrame: CGRect,
        pillSize: CGSize,
        visibleFrame: CGRect,
        rightMargin: CGFloat = 10
    ) -> CGRect {
        let x = visibleFrame.maxX - pillSize.width - rightMargin
        let desiredOriginY = expandedFrame.maxY - pillSize.height
        let minY = visibleFrame.minY + rightMargin
        let maxY = max(minY, visibleFrame.maxY - pillSize.height - rightMargin)
        let clampedY = min(max(desiredOriginY, minY), maxY)
        return CGRect(origin: CGPoint(x: x, y: clampedY), size: pillSize)
    }
}

public enum SecretInputSanitizer {
    public static func sanitizePastedSecret(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    public static func maskedPreview(_ secret: String) -> String {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.count <= 8 {
            return String(repeating: "•", count: max(4, trimmed.count))
        }
        let prefix = String(trimmed.prefix(4))
        let suffix = String(trimmed.suffix(4))
        return "\(prefix)••••••\(suffix)"
    }
}
