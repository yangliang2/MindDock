import AppKit
import MindDockCore
import SwiftUI

@MainActor
final class EdgeDockPanel: NSPanel {
    static let savedOriginDefaultsKey = "minddock.edgedock.origin"

    private let defaults: UserDefaults
    private var isProgrammaticMove = false
    private var isAdjustingFrame = false
    private var lastExpandedFrame: NSRect?

    init<Content: View>(rootView: Content, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let initialRect = NSRect(x: 0, y: 0, width: 320, height: 500)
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

        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.frame = initialRect
        contentView = hosting

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowDidMoveNotification(_:)),
            name: NSWindow.didMoveNotification,
            object: self
        )

        restoreSavedPositionOrSnapRightEdge()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        if !isProgrammaticMove && !isAdjustingFrame {
            let oldFrame = self.frame
            if oldFrame.width >= 260 {
                lastExpandedFrame = oldFrame
            }

            let visible = (self.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            let allVisibleFrames = NSScreen.screens.map(\.visibleFrame)

            // Transition 1: Expanded Dock -> Compact Edge Pill
            if oldFrame.width >= 260 && frameRect.width > 0 && frameRect.width < 220, let visible {
                isAdjustingFrame = true
                isProgrammaticMove = true
                defer {
                    isProgrammaticMove = false
                    isAdjustingFrame = false
                }
                let pillRect = PanelGeometryCalculator.collapsedPillFrame(
                    fromExpandedFrame: oldFrame,
                    pillSize: frameRect.size,
                    visibleFrame: visible,
                    rightMargin: 10
                )
                super.setFrame(pillRect, display: flag)
                return
            }

            // Transition 2: Compact Edge Pill -> Expanded Dock
            if oldFrame.width > 0 && oldFrame.width < 220 && frameRect.width >= 260 {
                isAdjustingFrame = true
                isProgrammaticMove = true
                defer {
                    isProgrammaticMove = false
                    isAdjustingFrame = false
                }
                let fallbackRightX = (visible?.maxX ?? 1440) - frameRect.width - 14
                let desiredX = loadSavedExpandedOrigin()?.x
                    ?? lastExpandedFrame?.origin.x
                    ?? fallbackRightX
                let desiredY = oldFrame.maxY - frameRect.height
                let clampedOrigin = PanelGeometryCalculator.clampedOrigin(
                    savedOrigin: CGPoint(x: desiredX, y: desiredY),
                    panelSize: frameRect.size,
                    visibleFrames: allVisibleFrames,
                    margin: 10
                )
                let expandedRect = NSRect(origin: clampedOrigin, size: frameRect.size)
                lastExpandedFrame = expandedRect
                super.setFrame(expandedRect, display: flag)
                return
            }

            // Transition 3: Same-width intrinsic height change -> preserve top edge (maxY)
            if oldFrame.height > 0
                && abs(frameRect.width - oldFrame.width) < 1
                && abs(frameRect.height - oldFrame.height) > 0.5 {
                isAdjustingFrame = true
                isProgrammaticMove = true
                defer {
                    isProgrammaticMove = false
                    isAdjustingFrame = false
                }
                let anchored = PanelGeometryCalculator.topAnchoredFrame(
                    proposedFrame: frameRect,
                    previousFrame: oldFrame,
                    visibleFrame: visible,
                    bottomMargin: 12
                )
                super.setFrame(anchored, display: flag)
                return
            }
        }

        super.setFrame(frameRect, display: flag)
    }

    @objc private func handleWindowDidMoveNotification(_ notification: Notification) {
        handleWindowDidMove()
    }

    private func handleWindowDidMove() {
        guard !isProgrammaticMove && !isAdjustingFrame else { return }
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

    func restoreSavedPositionOrSnapRightEdge() {
        contentView?.layoutSubtreeIfNeeded()
        let allVisible = NSScreen.screens.map(\.visibleFrame)
        guard let primaryVisible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }

        isProgrammaticMove = true
        defer { isProgrammaticMove = false }

        if frame.width < 220 {
            let referenceY: CGFloat
            if let saved = loadSavedExpandedOrigin() {
                referenceY = saved.y + 240
            } else {
                referenceY = primaryVisible.midY + 20
            }
            let referenceRect = NSRect(x: primaryVisible.maxX - 334, y: referenceY - 38, width: 320, height: 38)
            let pillRect = PanelGeometryCalculator.collapsedPillFrame(
                fromExpandedFrame: referenceRect,
                pillSize: frame.size,
                visibleFrame: primaryVisible,
                rightMargin: 10
            )
            setFrame(pillRect, display: true)
            return
        }

        if let saved = loadSavedExpandedOrigin() {
            let clamped = PanelGeometryCalculator.clampedOrigin(
                savedOrigin: saved,
                panelSize: frame.size,
                visibleFrames: allVisible,
                margin: 10
            )
            setFrameOrigin(clamped)
            lastExpandedFrame = frame
        } else {
            positionAtRightScreenEdge()
        }
    }

    func resetPositionToRightEdge() {
        defaults.removeObject(forKey: Self.savedOriginDefaultsKey)
        lastExpandedFrame = nil
        positionAtRightScreenEdge()
    }

    func positionAtRightScreenEdge() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        contentView?.layoutSubtreeIfNeeded()
        let visible = screen.visibleFrame
        let margin: CGFloat = frame.width < 220 ? 10 : 14
        let originX = visible.maxX - frame.width - margin
        let originY = visible.midY - (frame.height / 2)
        isProgrammaticMove = true
        defer { isProgrammaticMove = false }
        setFrameOrigin(NSPoint(x: originX, y: originY))
        if frame.width >= 260 {
            lastExpandedFrame = frame
        }
    }
}

@MainActor
final class QuickDropPanel: NSPanel {
    var onCancel: (() -> Void)?
    var onDidResignKey: (() -> Void)?

    private var isPositioningExplicitly = false
    private var isAdjustingFrame = false

    init<Content: View>(rootView: Content) {
        let initialRect = NSRect(x: 0, y: 0, width: 560, height: 132)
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

        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.frame = initialRect
        contentView = hosting

        centerNearUpperThird()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        if !isPositioningExplicitly && !isAdjustingFrame {
            let oldFrame = self.frame
            if oldFrame.height > 0 && abs(frameRect.height - oldFrame.height) > 0.5 {
                isAdjustingFrame = true
                defer { isAdjustingFrame = false }
                let visible = (self.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
                let anchored = PanelGeometryCalculator.topAnchoredFrame(
                    proposedFrame: frameRect,
                    previousFrame: oldFrame,
                    visibleFrame: visible,
                    bottomMargin: 20
                )
                super.setFrame(anchored, display: flag)
                return
            }
        }
        super.setFrame(frameRect, display: flag)
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override func resignKey() {
        super.resignKey()
        onDidResignKey?()
    }

    func centerNearUpperThird() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        contentView?.layoutSubtreeIfNeeded()
        let visible = screen.visibleFrame
        let originX = visible.midX - (frame.width / 2)
        let targetTopY = visible.minY + (visible.height * 0.78)
        let originY = max(visible.minY + 20, targetTopY - frame.height)
        isPositioningExplicitly = true
        defer { isPositioningExplicitly = false }
        setFrameOrigin(NSPoint(x: originX, y: originY))
    }
}
