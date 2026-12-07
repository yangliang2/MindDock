import AppKit
import MindDockCore
import SwiftUI

@MainActor
public final class AutoSizingHostingView<Content: View>: NSHostingView<Content> {
    public var onIntrinsicSizeInvalidated: ((NSSize) -> Void)?

    private var isSyncScheduled = false
    private var isMeasuringIntrinsicSize = false

    public required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = [.intrinsicContentSize]
        safeAreaRegions = []
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var needsLayout: Bool {
        didSet {
            if needsLayout {
                scheduleSizeSync()
            }
        }
    }

    public override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        scheduleSizeSync()
    }

    public override func layout() {
        super.layout()
        scheduleSizeSync()
    }

    public func measureFittingSize() -> NSSize {
        isMeasuringIntrinsicSize = true
        defer { isMeasuringIntrinsicSize = false }
        layoutSubtreeIfNeeded()
        return fittingSize
    }

    private func scheduleSizeSync() {
        guard !isMeasuringIntrinsicSize, !isSyncScheduled else { return }
        isSyncScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.performSizeSync()
            }
        }
    }

    private func performSizeSync() {
        isSyncScheduled = false
        let measured = measureFittingSize()
        guard measured.width > 0, measured.height > 0 else { return }
        onIntrinsicSizeInvalidated?(measured)
    }
}

@MainActor
public final class EdgeDockPanel: NSPanel {
    public static let savedOriginDefaultsKey = "minddock.edgedock.origin"

    private let defaults: UserDefaults
    private var isProgrammaticMove = false
    private var lastExpandedFrame: NSRect?

    public init<Content: View>(rootView: Content, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let initialRect = NSRect(x: 0, y: 0, width: 336, height: 360)
        super.init(
            contentRect: initialRect,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true

        let hosting = AutoSizingHostingView(rootView: rootView)
        hosting.frame = initialRect
        contentView = hosting

        hosting.onIntrinsicSizeInvalidated = { [weak self] fitting in
            self?.applyIntrinsicSize(fitting)
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowDidMoveNotification(_:)),
            name: NSWindow.didMoveNotification,
            object: self
        )

        restoreSavedPositionOrSnapRightEdge()
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    private func clampedPanelSize(for fitting: NSSize) -> NSSize {
        let visible = (self.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
        let maxAllowedHeight = max(120, (visible?.height ?? 900) - 24)
        let width = max(1, ceil(fitting.width))
        let height = max(1, min(ceil(fitting.height), maxAllowedHeight))
        return NSSize(width: width, height: height)
    }

    private func currentFittingPanelSize() -> NSSize {
        if let autoHosting = contentView as? any AutoSizingMeasurable {
            return clampedPanelSize(for: autoHosting.measureCurrentFittingSize())
        }
        contentView?.layoutSubtreeIfNeeded()
        if let fitting = contentView?.fittingSize, fitting.width > 0, fitting.height > 0 {
            return clampedPanelSize(for: fitting)
        }
        return frame.size
    }

    private func setProgrammaticFrame(_ targetRect: NSRect, display: Bool) {
        isProgrammaticMove = true
        defer { isProgrammaticMove = false }
        super.setFrame(targetRect, display: display)
    }

    public func applyIntrinsicSize(_ rawFittingSize: NSSize) {
        let newSize = clampedPanelSize(for: rawFittingSize)
        let oldFrame = self.frame
        guard abs(newSize.width - oldFrame.width) > 0.5 || abs(newSize.height - oldFrame.height) > 0.5 else {
            return
        }

        let visible = (self.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
        let allVisibleFrames = NSScreen.screens.map(\.visibleFrame)

        // Transition 1: Expanded Dock -> Compact Edge Pill
        if oldFrame.width >= 260 && newSize.width < 220 {
            lastExpandedFrame = oldFrame
            if let visible {
                let pillRect = PanelGeometryCalculator.collapsedPillFrame(
                    fromExpandedFrame: oldFrame,
                    pillSize: newSize,
                    visibleFrame: visible,
                    rightMargin: 10
                )
                setProgrammaticFrame(pillRect, display: true)
            } else {
                let fallbackRect = NSRect(
                    x: oldFrame.maxX - newSize.width,
                    y: oldFrame.maxY - newSize.height,
                    width: newSize.width,
                    height: newSize.height
                )
                setProgrammaticFrame(fallbackRect, display: true)
            }
            return
        }

        // Transition 2: Compact Edge Pill -> Expanded Dock
        if oldFrame.width < 220 && newSize.width >= 260 {
            let fallbackRightX = (visible?.maxX ?? oldFrame.maxX) - newSize.width - 14
            let desiredX = loadSavedExpandedOrigin()?.x
                ?? lastExpandedFrame?.origin.x
                ?? fallbackRightX
            let desiredY = oldFrame.maxY - newSize.height
            let clampedOrigin = PanelGeometryCalculator.clampedOrigin(
                savedOrigin: CGPoint(x: desiredX, y: desiredY),
                panelSize: newSize,
                visibleFrames: allVisibleFrames,
                margin: 10
            )
            let expandedRect = NSRect(origin: clampedOrigin, size: newSize)
            lastExpandedFrame = expandedRect
            setProgrammaticFrame(expandedRect, display: true)
            return
        }

        // Transition 3: Same-mode intrinsic size update (preserve top edge maxY)
        if newSize.width < 220, let visible {
            let pillRect = PanelGeometryCalculator.collapsedPillFrame(
                fromExpandedFrame: oldFrame,
                pillSize: newSize,
                visibleFrame: visible,
                rightMargin: 10
            )
            setProgrammaticFrame(pillRect, display: true)
            return
        }

        var proposedOriginX = oldFrame.origin.x
        if let visible {
            let minX = visible.minX + 10
            let maxX = max(minX, visible.maxX - newSize.width - 10)
            proposedOriginX = min(max(proposedOriginX, minX), maxX)
        }
        let proposed = NSRect(
            x: proposedOriginX,
            y: oldFrame.origin.y,
            width: newSize.width,
            height: newSize.height
        )
        let anchored = PanelGeometryCalculator.topAnchoredFrame(
            proposedFrame: proposed,
            previousFrame: oldFrame,
            visibleFrame: visible,
            bottomMargin: 12
        )
        if anchored.width >= 260 {
            lastExpandedFrame = anchored
        }
        setProgrammaticFrame(anchored, display: true)
    }

    @objc private func handleWindowDidMoveNotification(_ notification: Notification) {
        handleWindowDidMove()
    }

    private func handleWindowDidMove() {
        guard !isProgrammaticMove else { return }
        if frame.width >= 260 {
            lastExpandedFrame = frame
            defaults.set(NSStringFromPoint(frame.origin), forKey: Self.savedOriginDefaultsKey)
        }
    }

    private func loadSavedExpandedOrigin() -> NSPoint? {
        guard let raw = defaults.string(forKey: Self.savedOriginDefaultsKey), !raw.isEmpty else {
            return nil
        }
        return NSPointFromString(raw)
    }

    public func restoreSavedPositionOrSnapRightEdge() {
        let targetSize = currentFittingPanelSize()
        let allVisible = NSScreen.screens.map(\.visibleFrame)
        guard let primaryVisible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else {
            setProgrammaticFrame(NSRect(origin: frame.origin, size: targetSize), display: false)
            return
        }

        if targetSize.width < 220 {
            let referenceY: CGFloat
            if let saved = loadSavedExpandedOrigin() {
                referenceY = saved.y + 240
            } else {
                referenceY = primaryVisible.midY + 20
            }
            let referenceRect = NSRect(
                x: primaryVisible.maxX - 350,
                y: referenceY - 38,
                width: 336,
                height: 38
            )
            let pillRect = PanelGeometryCalculator.collapsedPillFrame(
                fromExpandedFrame: referenceRect,
                pillSize: targetSize,
                visibleFrame: primaryVisible,
                rightMargin: 10
            )
            setProgrammaticFrame(pillRect, display: true)
            return
        }

        if let saved = loadSavedExpandedOrigin() {
            let clamped = PanelGeometryCalculator.clampedOrigin(
                savedOrigin: saved,
                panelSize: targetSize,
                visibleFrames: allVisible,
                margin: 10
            )
            let restoredRect = NSRect(origin: clamped, size: targetSize)
            setProgrammaticFrame(restoredRect, display: true)
            lastExpandedFrame = restoredRect
        } else {
            positionAtRightScreenEdge(withSize: targetSize)
        }
    }

    public func resetPositionToRightEdge() {
        defaults.removeObject(forKey: Self.savedOriginDefaultsKey)
        lastExpandedFrame = nil
        positionAtRightScreenEdge()
    }

    public func positionAtRightScreenEdge() {
        positionAtRightScreenEdge(withSize: currentFittingPanelSize())
    }

    private func positionAtRightScreenEdge(withSize targetSize: NSSize) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            setProgrammaticFrame(NSRect(origin: frame.origin, size: targetSize), display: false)
            return
        }
        let visible = screen.visibleFrame
        let margin: CGFloat = targetSize.width < 220 ? 10 : 14
        let originX = visible.maxX - targetSize.width - margin
        let originY = visible.midY - (targetSize.height / 2)
        let targetRect = NSRect(
            origin: NSPoint(x: originX, y: originY),
            size: targetSize
        )
        setProgrammaticFrame(targetRect, display: true)
        if targetRect.width >= 260 {
            lastExpandedFrame = targetRect
        }
    }
}

@MainActor
public final class QuickDropPanel: NSPanel {
    public var onCancel: (() -> Void)?
    public var onDidResignKey: (() -> Void)?

    private var isProgrammaticFrameChange = false

    public init<Content: View>(rootView: Content) {
        let initialRect = NSRect(x: 0, y: 0, width: 560, height: 152)
        super.init(
            contentRect: initialRect,
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true

        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true

        let hosting = AutoSizingHostingView(rootView: rootView)
        hosting.frame = initialRect
        contentView = hosting

        hosting.onIntrinsicSizeInvalidated = { [weak self] fitting in
            self?.applyIntrinsicSize(fitting)
        }

        centerNearUpperThird()
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    private func clampedPanelSize(for fitting: NSSize) -> NSSize {
        let visible = (self.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
        let maxAllowedHeight = max(120, (visible?.height ?? 900) - 40)
        let width = max(1, ceil(fitting.width))
        let height = max(1, min(ceil(fitting.height), maxAllowedHeight))
        return NSSize(width: width, height: height)
    }

    private func currentFittingPanelSize() -> NSSize {
        if let autoHosting = contentView as? any AutoSizingMeasurable {
            return clampedPanelSize(for: autoHosting.measureCurrentFittingSize())
        }
        contentView?.layoutSubtreeIfNeeded()
        if let fitting = contentView?.fittingSize, fitting.width > 0, fitting.height > 0 {
            return clampedPanelSize(for: fitting)
        }
        return frame.size
    }

    private func setProgrammaticFrame(_ targetRect: NSRect, display: Bool) {
        isProgrammaticFrameChange = true
        defer { isProgrammaticFrameChange = false }
        super.setFrame(targetRect, display: display)
    }

    public override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        if !isProgrammaticFrameChange {
            let oldFrame = self.frame
            if oldFrame.height > 0 && abs(frameRect.height - oldFrame.height) > 0.5 {
                let visible = (self.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                let anchored = PanelGeometryCalculator.topAnchoredFrame(
                    proposedFrame: frameRect,
                    previousFrame: oldFrame,
                    visibleFrame: visible,
                    bottomMargin: 20
                )
                setProgrammaticFrame(anchored, display: flag)
                return
            }
        }
        super.setFrame(frameRect, display: flag)
    }

    public func applyIntrinsicSize(_ rawFittingSize: NSSize) {
        let newSize = clampedPanelSize(for: rawFittingSize)
        let oldFrame = self.frame
        guard abs(newSize.width - oldFrame.width) > 0.5 || abs(newSize.height - oldFrame.height) > 0.5 else {
            return
        }
        let visible = (self.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
        let proposed = NSRect(origin: oldFrame.origin, size: newSize)
        let anchored = PanelGeometryCalculator.topAnchoredFrame(
            proposedFrame: proposed,
            previousFrame: oldFrame,
            visibleFrame: visible,
            bottomMargin: 20
        )
        setProgrammaticFrame(anchored, display: true)
    }

    public override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    public override func resignKey() {
        super.resignKey()
        onDidResignKey?()
    }

    public func centerNearUpperThird() {
        let targetSize = currentFittingPanelSize()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            setProgrammaticFrame(NSRect(origin: frame.origin, size: targetSize), display: false)
            return
        }
        let visible = screen.visibleFrame
        let originX = visible.midX - (targetSize.width / 2)
        let targetTopY = visible.minY + (visible.height * 0.78)
        let originY = max(visible.minY + 20, targetTopY - targetSize.height)
        setProgrammaticFrame(
            NSRect(origin: NSPoint(x: originX, y: originY), size: targetSize),
            display: true
        )
    }
}

@MainActor
private protocol AutoSizingMeasurable: AnyObject {
    func measureCurrentFittingSize() -> NSSize
}

extension AutoSizingHostingView: AutoSizingMeasurable {
    fileprivate func measureCurrentFittingSize() -> NSSize {
        measureFittingSize()
    }
}
