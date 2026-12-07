import Combine
import Foundation
import MindDockCore
import SwiftUI

public enum DropLaneChoice: String, CaseIterable, Sendable {
    case auto
    case work
    case life

    public var label: String {
        switch self {
        case .auto: return "自动分道"
        case .work: return "工作"
        case .life: return "生活"
        }
    }
}

public enum QuickBarMode: String, CaseIterable, Sendable {
    case drop
    case recall

    public var label: String {
        switch self {
        case .drop: return "闪投"
        case .recall: return "打捞"
        }
    }
}

public struct UndoableSinkRecord: Sendable, Equatable {
    public let sunkItemId: String
    public let promotedItemId: String?

    public init(sunkItemId: String, promotedItemId: String?) {
        self.sunkItemId = sunkItemId
        self.promotedItemId = promotedItemId
    }
}

@MainActor
public final class DockViewModel: ObservableObject {
    public static let dockCollapsedDefaultsKey = "minddock.edgedock.collapsed"

    public let engine: DockEngine
    public let voiceController: VoiceCaptureController
    public let settingsStore: MindDockSettingsStore
    private let defaults: UserDefaults

    @Published public private(set) var snapshot: DockSnapshot
    @Published public private(set) var queuedItems: [DockItem] = []
    @Published public var isQueueExpanded: Bool = false
    @Published public var isDockCollapsed: Bool

    @Published public var statusBanner: String?
    @Published public private(set) var lastUndoableAction: UndoableSinkRecord?
    @Published public var draftText: String = ""
    @Published public var dropLaneChoice: DropLaneChoice = .auto
    @Published public private(set) var speechLocale: SpeechLocale

    @Published public private(set) var quickDropShortcut: QuickDropShortcutPreset
    @Published public private(set) var toggleDockShortcut: ToggleDockShortcutPreset
    @Published public var hotKeyReport: HotKeyRegistrationReport
    @Published public var isShortcutConflictBannerDismissed: Bool = false
    @Published public private(set) var hasMobileBridgeConfigured: Bool

    @Published public var quickBarMode: QuickBarMode = .drop
    @Published public var recallQuery: String = ""
    @Published public private(set) var recallResults: [DockItem] = []
    @Published public private(set) var isRecalling: Bool = false

    private var cancellables = Set<AnyCancellable>()
    public var onStateChanged: (() -> Void)?
    public var onShortcutsChanged: ((QuickDropShortcutPreset, ToggleDockShortcutPreset) -> HotKeyRegistrationReport)?

    public init(
        engine: DockEngine,
        voiceController: VoiceCaptureController? = nil,
        settingsStore: MindDockSettingsStore = MindDockSettingsStore(),
        initialSettings: MindDockSettings? = nil,
        defaults: UserDefaults = .standard
    ) throws {
        let resolvedSettings = initialSettings ?? settingsStore.load()
        self.engine = engine
        self.settingsStore = settingsStore
        self.defaults = defaults
        self.speechLocale = resolvedSettings.speechLocale
        self.quickDropShortcut = resolvedSettings.quickDropShortcut
        self.toggleDockShortcut = resolvedSettings.toggleDockShortcut
        self.hotKeyReport = HotKeyRegistrationReport(
            quickDropShortcut: resolvedSettings.quickDropShortcut,
            toggleDockShortcut: resolvedSettings.toggleDockShortcut
        )
        self.hasMobileBridgeConfigured = resolvedSettings.mobileBridgeConfig != nil
        self.isDockCollapsed = defaults.bool(forKey: Self.dockCollapsedDefaultsKey)
        self.voiceController = voiceController ?? VoiceCaptureController(
            intelligenceClient: engine.intelligenceClient,
            hasASRFallbackEndpoint: engine.intelligenceClient.hasAudioTranscriptionEndpoint,
            speechLocale: resolvedSettings.speechLocale
        )
        let initialSnap = try engine.getDock()
        self.snapshot = initialSnap
        self.queuedItems = (try? engine.queuedItems(lane: initialSnap.lane)) ?? []

        self.voiceController.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        engine.onDockChanged = { [weak self] in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    public var canUndoLastAction: Bool {
        lastUndoableAction != nil
    }

    public var activeShortcutConflictHint: String? {
        guard !isShortcutConflictBannerDismissed else { return nil }
        return hotKeyReport.conflictHintMessage
    }

    public var predictedLaneForDraft: Lane {
        switch dropLaneChoice {
        case .work:
            return .work
        case .life:
            return .life
        case .auto:
            let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return snapshot.activeLane
            }
            return DockEngine.inferLaneLocally(for: draftText)
        }
    }

    public func setDockCollapsed(_ collapsed: Bool) {
        guard isDockCollapsed != collapsed else { return }
        isDockCollapsed = collapsed
        defaults.set(collapsed, forKey: Self.dockCollapsedDefaultsKey)
    }

    public func toggleDockCollapsed() {
        setDockCollapsed(!isDockCollapsed)
    }

    public func switchQuickDropShortcut(_ preset: QuickDropShortcutPreset) {
        var current = settingsStore.load()
        current.quickDropShortcut = preset
        if preset == .optionD && current.toggleDockShortcut == .optionShiftSpace {
            current.toggleDockShortcut = .optionShiftD
        } else if preset == .ctrlOptionSpace && current.toggleDockShortcut == .optionShiftSpace {
            current.toggleDockShortcut = .ctrlOptionShiftSpace
        }
        try? settingsStore.save(current)
        isShortcutConflictBannerDismissed = false
        applySettings(current, customBanner: "✓ 呼出快捷键已切换为 \(preset.displaySymbol)")
    }

    public func dismissStatusBanner() {
        statusBanner = nil
        lastUndoableAction = nil
    }

    private func reloadSnapshotAndQueue() throws {
        let updated = try engine.getDock()
        snapshot = updated
        let queue = try engine.queuedItems(lane: updated.lane)
        queuedItems = queue
        if queue.isEmpty {
            isQueueExpanded = false
        }
    }

    public func refresh() {
        do {
            try reloadSnapshotAndQueue()
            onStateChanged?()
        } catch {
            statusBanner = "本地存储异常：\(error.localizedDescription)"
        }
    }

    public func setQuickBarMode(_ mode: QuickBarMode) {
        if mode != .drop {
            stopVoiceCapture()
        }
        quickBarMode = mode
        if mode == .recall && recallQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recallResults = (try? Array(engine.deepItems().prefix(5))) ?? []
        }
    }

    public func beginVoiceMicPress() {
        voiceController.beginMicPress(currentDraft: draftText) { [weak self] updatedText in
            self?.draftText = updatedText
        }
    }

    public func endVoiceMicPress() {
        voiceController.endMicPress()
    }

    public func toggleVoiceCapture() {
        voiceController.toggleCapture(currentDraft: draftText) { [weak self] updatedText in
            self?.draftText = updatedText
        }
    }

    public func setSpeechLocale(_ locale: SpeechLocale) {
        guard speechLocale != locale else { return }
        speechLocale = locale
        voiceController.speechLocale = locale
        var currentSettings = settingsStore.load()
        currentSettings.speechLocale = locale
        try? settingsStore.save(currentSettings)
        let adapters = MindDockRuntimeAdapters.make(from: currentSettings)
        engine.applyAdapters(adapters)
        voiceController.updateIntelligenceClient(
            adapters.intelligenceClient,
            hasASRFallbackEndpoint: adapters.intelligenceClient.hasAudioTranscriptionEndpoint,
            speechLocale: locale
        )
        onStateChanged?()
    }

    public func stopVoiceCapture() {
        voiceController.stopCapture(finalizeWithASRIfNeeded: false)
    }

    public func cancelQuickBarSession() {
        voiceController.cancelCapture()
    }

    @discardableResult
    public func submitDraftDrop() -> Bool {
        stopVoiceCapture()

        let raw = draftText
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }

        let explicitLane: Lane?
        switch dropLaneChoice {
        case .auto: explicitLane = nil
        case .work: explicitLane = .work
        case .life: explicitLane = .life
        }

        do {
            let item = try engine.drop(raw, lane: explicitLane)
            draftText = ""
            dropLaneChoice = .auto
            lastUndoableAction = nil
            try reloadSnapshotAndQueue()
            if item.lane != snapshot.activeLane {
                statusBanner = "已闪投至\(item.lane.displayTitle)后台 · AI 正在备料"
            } else if item.status == .queued {
                statusBanner = "3 个泊位已满 · 已排入候补队列（先进先出）"
            } else {
                statusBanner = "已停靠至\(item.lane.dockTitle)"
            }
            onStateChanged?()
            return true
        } catch {
            statusBanner = "闪投失败：\(error.localizedDescription)"
            return false
        }
    }

    public func performRecall() async {
        let trimmed = recallQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            recallResults = (try? Array(engine.deepItems().prefix(5))) ?? []
            isRecalling = false
            return
        }

        isRecalling = true
        defer { isRecalling = false }
        do {
            recallResults = try await engine.recall(query: trimmed)
        } catch {
            statusBanner = "打捞失败：\(error.localizedDescription)"
            recallResults = []
        }
    }

    @discardableResult
    public func resurfaceFromRecall(id: String) -> DockItem? {
        do {
            let item = try engine.resurface(id: id)
            recallResults.removeAll { $0.id == id }
            lastUndoableAction = nil
            try reloadSnapshotAndQueue()
            if item.status == .docked {
                statusBanner = "已捞回\(item.lane.dockTitle)泊位"
            } else {
                statusBanner = "3 个泊位已满 · 已捞回\(item.lane.displayTitle)候补队列"
            }
            onStateChanged?()
            return item
        } catch {
            statusBanner = "捞回失败：\(error.localizedDescription)"
            return nil
        }
    }

    /// Instant local lane selection at the Mac desk — NEVER sends unsolicited outbound phone pushes.
    public func selectLaneAtDesk(_ lane: Lane) {
        do {
            _ = try engine.shift(to: lane)
            try reloadSnapshotAndQueue()
            onStateChanged?()
        } catch {
            lastUndoableAction = nil
            statusBanner = "切换停靠台失败：\(error.localizedDescription)"
        }
    }

    /// Full Work ↔ Life transition shift (screen lock/sleep departure, wake arrival, or explicit menu push).
    public func performTransitionShift(to lane: Lane) {
        do {
            _ = try engine.shift(to: lane)
            lastUndoableAction = nil
            try reloadSnapshotAndQueue()
            statusBanner = "已换场至\(lane.dockTitle)"
            onStateChanged?()
            let engineRef = self.engine
            Task { [weak self] in
                do {
                    let result = try await engineRef.shiftAndSync(to: lane)
                    await MainActor.run {
                        guard let self else { return }
                        self.snapshot = result.snapshot
                        self.queuedItems = (try? self.engine.queuedItems(lane: result.snapshot.lane)) ?? []
                        if self.queuedItems.isEmpty {
                            self.isQueueExpanded = false
                        }
                        if result.pushedLifeDock {
                            self.lastUndoableAction = nil
                            self.statusBanner = "已换场至生活 · 生活泊位已推送到手机飞书"
                        } else if let report = result.syncReport,
                                  (!report.droppedItems.isEmpty || !report.resolvedItems.isEmpty) {
                            self.lastUndoableAction = nil
                            self.statusBanner = "已同步手机飞书：新接入 \(report.droppedItems.count) 条闪投，办结 \(report.resolvedItems.count) 项"
                        }
                        self.onStateChanged?()
                    }
                } catch {
                    await MainActor.run {
                        self?.lastUndoableAction = nil
                        self?.statusBanner = "手机飞书提示：\(error.localizedDescription)"
                    }
                }
            }
        } catch {
            lastUndoableAction = nil
            statusBanner = "换场失败：\(error.localizedDescription)"
        }
    }

    public func handleSystemDeparture() {
        performTransitionShift(to: .life)
    }

    public func handleSystemArrival() {
        performTransitionShift(to: .work)
    }

    public func applySettings(_ settings: MindDockSettings, customBanner: String? = nil) {
        let shortcutsChanged = (quickDropShortcut != settings.quickDropShortcut)
            || (toggleDockShortcut != settings.toggleDockShortcut)
        speechLocale = settings.speechLocale
        quickDropShortcut = settings.quickDropShortcut
        toggleDockShortcut = settings.toggleDockShortcut
        hasMobileBridgeConfigured = settings.mobileBridgeConfig != nil
        if shortcutsChanged {
            isShortcutConflictBannerDismissed = false
        }

        let adapters = MindDockRuntimeAdapters.make(from: settings)
        engine.applyAdapters(adapters)
        voiceController.updateIntelligenceClient(
            adapters.intelligenceClient,
            hasASRFallbackEndpoint: adapters.intelligenceClient.hasAudioTranscriptionEndpoint,
            speechLocale: settings.speechLocale
        )
        if let report = onShortcutsChanged?(settings.quickDropShortcut, settings.toggleDockShortcut) {
            hotKeyReport = report
        }
        lastUndoableAction = nil
        statusBanner = customBanner ?? "配置已保存并即时生效"
        onStateChanged?()
    }

    public func testIntelligenceConnection() async throws -> String {
        try await engine.testIntelligenceConnection()
    }

    public func triggerTestMobilePush() async throws -> MobilePushTestResult {
        let result = try await engine.testMobilePush()
        lastUndoableAction = nil
        if result.usedSamplePreview {
            statusBanner = "已向手机飞书发送锁屏预览示例"
        } else {
            statusBanner = "已推送 \(result.pushedBerthCount) 个生活泊位到手机锁屏"
        }
        onStateChanged?()
        return result
    }

    public func triggerManualMobileSync() async throws -> MobileSyncReport {
        let report = try await engine.syncMobileBridge()
        try? reloadSnapshotAndQueue()
        lastUndoableAction = nil
        if !report.droppedItems.isEmpty || !report.resolvedItems.isEmpty {
            statusBanner = "已同步手机飞书：新增 \(report.droppedItems.count) 条闪投，办结 \(report.resolvedItems.count) 项"
        } else {
            statusBanner = "手机飞书已是最新状态"
        }
        onStateChanged?()
        return report
    }

    public func syncMobileBridgeInBackground(manual: Bool = false) {
        Task { [weak self] in
            guard let self else { return }
            do {
                if manual {
                    _ = try await self.triggerManualMobileSync()
                } else {
                    let report = try await self.engine.syncMobileBridge()
                    try? self.reloadSnapshotAndQueue()
                    if !report.droppedItems.isEmpty || !report.resolvedItems.isEmpty {
                        self.lastUndoableAction = nil
                        self.statusBanner = "已同步手机飞书：新增 \(report.droppedItems.count) 条闪投，办结 \(report.resolvedItems.count) 项"
                    }
                    self.onStateChanged?()
                }
            } catch {
                if manual {
                    self.lastUndoableAction = nil
                    self.statusBanner = "手机同步失败：\(error.localizedDescription)"
                }
            }
        }
    }

    public func resolve(id: String) {
        do {
            let result = try engine.resolveBerth(id: id)
            try reloadSnapshotAndQueue()
            lastUndoableAction = UndoableSinkRecord(
                sunkItemId: result.sunkItem.id,
                promotedItemId: result.promotedItem?.id
            )
            if result.promotedItem != nil {
                statusBanner = "✓ 已办结沉入深海 · 候补首项已自动递补"
            } else {
                statusBanner = "✓ 已办结沉入深海 · 泊位已留白"
            }
            onStateChanged?()
        } catch {
            lastUndoableAction = nil
            statusBanner = "办结失败：\(error.localizedDescription)"
        }
    }

    public func promoteQueuedItem(id: String) {
        do {
            let promoted = try engine.promoteQueuedItem(id: id)
            lastUndoableAction = nil
            try reloadSnapshotAndQueue()
            statusBanner = "↑ 已将候补事项提前调入\(promoted.lane.dockTitle)泊位"
            onStateChanged?()
        } catch {
            lastUndoableAction = nil
            statusBanner = "提前上台失败：\(error.localizedDescription)"
        }
    }

    public func undoLastAction() {
        guard let undoRecord = lastUndoableAction else { return }
        lastUndoableAction = nil
        do {
            let restored = try engine.undoSink(
                sunkItemId: undoRecord.sunkItemId,
                demotePromotedItemId: undoRecord.promotedItemId
            )
            try reloadSnapshotAndQueue()
            if restored.status == .docked {
                statusBanner = "↩ 已撤销并恢复至\(restored.lane.dockTitle)泊位"
            } else {
                statusBanner = "↩ 已撤销并恢复至\(restored.lane.displayTitle)候补队列"
            }
            onStateChanged?()
        } catch {
            statusBanner = "撤销失败：\(error.localizedDescription)"
        }
    }

    public func flipLane(id: String) {
        do {
            let updated = try engine.reclassify(id: id, to: .flipLane)
            lastUndoableAction = nil
            try reloadSnapshotAndQueue()
            let placement = updated.status == .docked ? "泊位" : "候补队列"
            statusBanner = "已切到\(updated.lane.displayTitle)\(placement)"
            onStateChanged?()
        } catch {
            lastUndoableAction = nil
            statusBanner = "切换分道失败：\(error.localizedDescription)"
        }
    }

    public func sinkToDeep(id: String) {
        do {
            let result = try engine.resolveBerth(id: id)
            try reloadSnapshotAndQueue()
            lastUndoableAction = UndoableSinkRecord(
                sunkItemId: result.sunkItem.id,
                promotedItemId: result.promotedItem?.id
            )
            if result.promotedItem != nil {
                statusBanner = "↓ 已沉入深海 · 候补首项已自动递补"
            } else {
                statusBanner = "↓ 已沉入深海留存"
            }
            onStateChanged?()
        } catch {
            lastUndoableAction = nil
            statusBanner = "沉底失败：\(error.localizedDescription)"
        }
    }

    public func cycleDropLaneChoice() {
        let all = DropLaneChoice.allCases
        if let idx = all.firstIndex(of: dropLaneChoice) {
            dropLaneChoice = all[(idx + 1) % all.count]
        }
    }
}
