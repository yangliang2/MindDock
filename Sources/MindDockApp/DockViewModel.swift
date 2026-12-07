import Combine
import Foundation
import MindDockCore
import SwiftUI

enum DropLaneChoice: String, CaseIterable, Sendable {
    case auto
    case work
    case life

    var label: String {
        switch self {
        case .auto: return "自动分道"
        case .work: return "工作"
        case .life: return "生活"
        }
    }
}

enum QuickBarMode: String, CaseIterable, Sendable {
    case drop
    case recall

    var label: String {
        switch self {
        case .drop: return "闪投"
        case .recall: return "打捞"
        }
    }
}

struct UndoableSinkRecord: Sendable, Equatable {
    let sunkItemId: String
    let promotedItemId: String?
}

@MainActor
final class DockViewModel: ObservableObject {
    static let dockCollapsedDefaultsKey = "minddock.edgedock.collapsed"

    let engine: DockEngine
    let voiceController: VoiceCaptureController
    let settingsStore: MindDockSettingsStore
    private let defaults: UserDefaults

    @Published private(set) var snapshot: DockSnapshot
    @Published private(set) var queuedItems: [DockItem] = []
    @Published var isQueueExpanded: Bool = false
    @Published var isDockCollapsed: Bool

    @Published var statusBanner: String?
    @Published private(set) var lastUndoableAction: UndoableSinkRecord?
    @Published var draftText: String = ""
    @Published var dropLaneChoice: DropLaneChoice = .auto
    @Published private(set) var speechLocale: SpeechLocale

    @Published private(set) var quickDropShortcut: QuickDropShortcutPreset
    @Published private(set) var toggleDockShortcut: ToggleDockShortcutPreset
    @Published var hotKeyReport: HotKeyRegistrationReport
    @Published var isShortcutConflictBannerDismissed: Bool = false
    @Published private(set) var hasMobileBridgeConfigured: Bool

    @Published var quickBarMode: QuickBarMode = .drop
    @Published var recallQuery: String = ""
    @Published private(set) var recallResults: [DockItem] = []
    @Published private(set) var isRecalling: Bool = false

    private var cancellables = Set<AnyCancellable>()
    var onStateChanged: (() -> Void)?
    var onShortcutsChanged: ((QuickDropShortcutPreset, ToggleDockShortcutPreset) -> HotKeyRegistrationReport)?

    init(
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

    var canUndoLastAction: Bool {
        lastUndoableAction != nil
    }

    var activeShortcutConflictHint: String? {
        guard !isShortcutConflictBannerDismissed else { return nil }
        return hotKeyReport.conflictHintMessage
    }

    var predictedLaneForDraft: Lane {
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

    func setDockCollapsed(_ collapsed: Bool) {
        guard isDockCollapsed != collapsed else { return }
        isDockCollapsed = collapsed
        defaults.set(collapsed, forKey: Self.dockCollapsedDefaultsKey)
    }

    func toggleDockCollapsed() {
        setDockCollapsed(!isDockCollapsed)
    }

    func switchQuickDropShortcut(_ preset: QuickDropShortcutPreset) {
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

    func dismissStatusBanner() {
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

    func refresh() {
        do {
            try reloadSnapshotAndQueue()
            onStateChanged?()
        } catch {
            statusBanner = "本地存储异常：\(error.localizedDescription)"
        }
    }

    func setQuickBarMode(_ mode: QuickBarMode) {
        if mode != .drop {
            stopVoiceCapture()
        }
        quickBarMode = mode
        if mode == .recall && recallQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recallResults = (try? Array(engine.deepItems().prefix(5))) ?? []
        }
    }

    func beginVoiceMicPress() {
        voiceController.beginMicPress(currentDraft: draftText) { [weak self] updatedText in
            self?.draftText = updatedText
        }
    }

    func endVoiceMicPress() {
        voiceController.endMicPress()
    }

    func toggleVoiceCapture() {
        voiceController.toggleCapture(currentDraft: draftText) { [weak self] updatedText in
            self?.draftText = updatedText
        }
    }

    func setSpeechLocale(_ locale: SpeechLocale) {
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

    func stopVoiceCapture() {
        voiceController.stopCapture(finalizeWithASRIfNeeded: false)
    }

    func cancelQuickBarSession() {
        voiceController.cancelCapture()
    }

    @discardableResult
    func submitDraftDrop() -> Bool {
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

    func performRecall() async {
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
    func resurfaceFromRecall(id: String) -> DockItem? {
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
    func selectLaneAtDesk(_ lane: Lane) {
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
    func performTransitionShift(to lane: Lane) {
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

    func handleSystemDeparture() {
        performTransitionShift(to: .life)
    }

    func handleSystemArrival() {
        performTransitionShift(to: .work)
    }

    func applySettings(_ settings: MindDockSettings, customBanner: String? = nil) {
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

    func testIntelligenceConnection() async throws -> String {
        try await engine.testIntelligenceConnection()
    }

    func triggerTestMobilePush() async throws -> MobilePushTestResult {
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

    func triggerManualMobileSync() async throws -> MobileSyncReport {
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

    func syncMobileBridgeInBackground(manual: Bool = false) {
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

    func resolve(id: String) {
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

    func promoteQueuedItem(id: String) {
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

    func undoLastAction() {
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

    func flipLane(id: String) {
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

    func sinkToDeep(id: String) {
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

    func cycleDropLaneChoice() {
        let all = DropLaneChoice.allCases
        if let idx = all.firstIndex(of: dropLaneChoice) {
            dropLaneChoice = all[(idx + 1) % all.count]
        }
    }
}
