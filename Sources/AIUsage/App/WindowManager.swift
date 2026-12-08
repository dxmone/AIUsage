import AppKit
import SwiftUI
import Combine

// MARK: - Non-Activating Floating Panel

final class FloatingOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }
}

// MARK: - NSHostingView with Always-Active Hover Tracking + 120fps Native Screen-Coordinate Dragging

final class HoverTrackingHostingView<Content: View>: NSHostingView<Content> {
    var onHoverChanged: ((Bool) -> Void)?
    var isDraggable: Bool = false
    var onDragBegan: (() -> Void)?
    var onDragMoved: ((NSPoint, CGPoint) -> Void)?   // (startWindowOrigin, screenDelta)
    var onDragEnded: (() -> Void)?
    var onSingleClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?

    private var trackingArea: NSTrackingArea?
    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var isDraggingNow: Bool = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if isDraggable {
            let local = convert(point, from: superview)
            return bounds.contains(local) ? self : nil
        }
        return super.hitTest(point)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if !isDraggingNow {
            onHoverChanged?(true)
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if !isDraggingNow {
            onHoverChanged?(false)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isDraggable else {
            super.mouseDown(with: event)
            return
        }
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
        isDraggingNow = false

        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDraggable else {
            super.mouseDragged(with: event)
            return
        }
        let current = NSEvent.mouseLocation
        let dx = current.x - dragStartMouse.x
        let dy = current.y - dragStartMouse.y

        if !isDraggingNow && hypot(dx, dy) >= 3.0 {
            isDraggingNow = true
            NSCursor.closedHand.push()
            onDragBegan?()
        }

        if isDraggingNow {
            onDragMoved?(dragStartOrigin, CGPoint(x: dx, y: dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard isDraggable else {
            super.mouseUp(with: event)
            return
        }
        if isDraggingNow {
            isDraggingNow = false
            NSCursor.pop()
            onDragEnded?()
        } else if event.clickCount == 1 {
            onSingleClick?()
        }
    }
}

// MARK: - Window Manager

@MainActor
final class WindowManager: NSObject, NSWindowDelegate {
    let appState: AppState

    private var pillPanel: FloatingOverlayPanel?
    private var popoverPanel: FloatingOverlayPanel?
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?

    private var pillHostingView: HoverTrackingHostingView<NotchPillView>?
    private var popoverHostingView: HoverTrackingHostingView<UsagePopoverView>?

    private var hideWorkItem: DispatchWorkItem?
    private var globalClickMonitor: Any?
    private var screenObserver: Any?
    private var isPopoverVisible: Bool = false
    private var isDraggingPill: Bool = false
    private var suppressNextOffsetRelayout: Bool = false

    init(appState: AppState) {
        self.appState = appState
        super.init()

        appState.onSettingsChanged = { [weak self] newSettings, oldSettings in
            guard let self else { return }
            if self.suppressNextOffsetRelayout {
                self.suppressNextOffsetRelayout = false
                return
            }
            if newSettings.menuBarMode != oldSettings.menuBarMode {
                self.updateMenuBarIcon()
            }
            if newSettings.edge != oldSettings.edge {
                // Reset offset when changing screen edge
                self.suppressNextOffsetRelayout = true
                self.appState.settings.edgeOffsetFraction = 0
            }
            self.layoutPillWindow(animated: true)
            if self.isPopoverVisible {
                self.layoutPopoverWindow(animated: true)
            }
        }

        appState.onAccountsChanged = { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async {
                self.layoutPillWindow(animated: false)
                if self.isPopoverVisible {
                    self.layoutPopoverWindow(animated: false)
                }
            }
        }

        appState.onPopoverContentResized = { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async {
                if self.isPopoverVisible {
                    self.layoutPopoverWindow(animated: false)
                }
            }
        }

        appState.onOpenSettingsRequested = { [weak self] tab in
            self?.showSettingsWindow(tab: tab)
        }

        appState.onResetPillPositionRequested = { [weak self] in
            self?.layoutPillWindow(animated: true)
            if self?.isPopoverVisible == true {
                self?.layoutPopoverWindow(animated: true)
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.layoutPillWindow(animated: false)
                if self?.isPopoverVisible == true {
                    self?.layoutPopoverWindow(animated: false)
                }
            }
        }
    }

    func start() {
        setupPillWindow()
        setupPopoverWindow()
        updateMenuBarIcon()
        layoutPillWindow(animated: false)
    }

    // MARK: - Pill Window Setup

    private func setupPillWindow() {
        let panel = FloatingOverlayPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 36))

        let pillView = NotchPillView(appState: appState, isPreview: false)

        let hosting = HoverTrackingHostingView(rootView: pillView)
        hosting.isDraggable = true

        hosting.onHoverChanged = { [weak self] hovering in
            guard let self, !self.isDraggingPill else { return }
            self.appState.isHoveringPill = hovering
            if hovering {
                self.cancelPendingHide()
                self.layoutPillWindow(animated: false)
                self.showPopover()
            } else {
                self.scheduleHideIfUnfocused()
            }
        }

        hosting.onDragBegan = { [weak self] in
            guard let self else { return }
            self.isDraggingPill = true
            self.cancelPendingHide()
        }

        hosting.onDragMoved = { [weak self] startOrigin, screenDelta in
            self?.applyLivePillDrag(startOrigin: startOrigin, screenDelta: screenDelta)
        }

        hosting.onDragEnded = { [weak self] in
            self?.finishPillDrag()
        }

        hosting.onDoubleClick = { [weak self] in
            guard let self else { return }
            self.appState.settings.edgeOffsetFraction = 0
            self.layoutPillWindow(animated: true)
            if self.isPopoverVisible {
                self.layoutPopoverWindow(animated: true)
            }
        }

        hosting.onSingleClick = { [weak self] in
            guard let self else { return }
            if self.isPopoverVisible && self.appState.isPopoverPinned {
                self.appState.isPopoverPinned = false
                self.hidePopover()
            } else {
                self.appState.isPopoverPinned = true
                self.showPopover()
            }
        }

        panel.contentView = hosting
        panel.orderFrontRegardless()
        self.pillPanel = panel
        self.pillHostingView = hosting
    }

    // MARK: - Popover Window Setup

    private func setupPopoverWindow() {
        let panel = FloatingOverlayPanel(contentRect: NSRect(x: 0, y: 0, width: 416, height: 360))
        panel.alphaValue = 0

        let popoverView = UsagePopoverView(appState: appState)
        let hosting = HoverTrackingHostingView(rootView: popoverView)
        hosting.onHoverChanged = { [weak self] hovering in
            guard let self else { return }
            self.appState.isHoveringPopover = hovering
            if hovering {
                self.cancelPendingHide()
            } else {
                self.scheduleHideIfUnfocused()
            }
        }

        panel.contentView = hosting
        self.popoverPanel = panel
        self.popoverHostingView = hosting
    }

    // MARK: - Hover & Popover Presentation

    func showPopover() {
        guard let popoverPanel else { return }
        cancelPendingHide()

        layoutPopoverWindow(animated: false)

        if !isPopoverVisible {
            isPopoverVisible = true
            popoverPanel.alphaValue = 0
            popoverPanel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                popoverPanel.animator().alphaValue = 1
            }
            installGlobalClickMonitor()
        }
    }

    func hidePopover() {
        guard let popoverPanel, isPopoverVisible else { return }
        isPopoverVisible = false
        appState.isPopoverPinned = false
        removeGlobalClickMonitor()

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            popoverPanel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                if self?.isPopoverVisible == false {
                    self?.popoverPanel?.orderOut(nil)
                    self?.layoutPillWindow(animated: false)
                }
            }
        })
    }

    private func cancelPendingHide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
    }

    private func scheduleHideIfUnfocused() {
        cancelPendingHide()
        guard !appState.isPopoverPinned else { return }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if !self.appState.isHoveringPill && !self.appState.isHoveringPopover && !self.appState.isPopoverPinned {
                    self.hidePopover()
                }
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26, execute: work)
    }

    private func installGlobalClickMonitor() {
        removeGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPopoverVisible else { return }
                let mouseLoc = NSEvent.mouseLocation
                let inPill = self.pillPanel?.frame.contains(mouseLoc) ?? false
                let inPopover = self.popoverPanel?.frame.contains(mouseLoc) ?? false
                if !inPill && !inPopover {
                    self.hidePopover()
                }
            }
        }
    }

    private func removeGlobalClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    // MARK: - Positioning & Dragging Along Any Edge

    private func targetScreen() -> NSScreen {
        let screenId = appState.settings.screenIdentifier
        if screenId != "Automatic",
           let match = NSScreen.screens.first(where: { $0.localizedName == screenId }) {
            return match
        }
        return NSScreen.screens.first ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Pure 120fps native AppKit window move — zero SwiftUI re-renders, zero animations, zero disk writes during drag.
    private func applyLivePillDrag(startOrigin: NSPoint, screenDelta: CGPoint) {
        guard let pillPanel else { return }
        let screen = targetScreen()
        let sFrame = screen.frame
        let pSize = pillPanel.frame.size

        var newOrigin = startOrigin
        switch appState.settings.edge {
        case .top:
            newOrigin.x = round(min(sFrame.maxX - pSize.width - 8, max(sFrame.minX + 8, startOrigin.x + screenDelta.x)))
            newOrigin.y = round(sFrame.maxY - pSize.height)
        case .bottom:
            newOrigin.x = round(min(sFrame.maxX - pSize.width - 8, max(sFrame.minX + 8, startOrigin.x + screenDelta.x)))
            newOrigin.y = round(sFrame.minY)
        case .left:
            newOrigin.x = round(sFrame.minX)
            newOrigin.y = round(min(sFrame.maxY - pSize.height - 32, max(sFrame.minY + 12, startOrigin.y + screenDelta.y)))
        case .right:
            newOrigin.x = round(sFrame.maxX - pSize.width)
            newOrigin.y = round(min(sFrame.maxY - pSize.height - 32, max(sFrame.minY + 12, startOrigin.y + screenDelta.y)))
        }

        pillPanel.setFrameOrigin(newOrigin)

        // Move the popover in lockstep using pure origin arithmetic (no SwiftUI layout pass)
        if isPopoverVisible, let popoverPanel {
            let pFrame = pillPanel.frame
            let popSize = popoverPanel.frame.size
            let vis = screen.visibleFrame
            let gap: CGFloat = 8
            var px: CGFloat
            var py: CGFloat
            switch appState.settings.edge {
            case .top:
                px = pFrame.midX - popSize.width / 2
                py = pFrame.minY - popSize.height - gap
            case .bottom:
                px = pFrame.midX - popSize.width / 2
                py = pFrame.maxY + gap
            case .left:
                px = pFrame.maxX + gap
                py = pFrame.midY - popSize.height / 2
            case .right:
                px = pFrame.minX - popSize.width - gap
                py = pFrame.midY - popSize.height / 2
            }
            px = round(min(vis.maxX - popSize.width - 10, max(vis.minX + 10, px)))
            py = round(min(sFrame.maxY - popSize.height - 10, max(vis.minY + 10, py)))
            popoverPanel.setFrameOrigin(NSPoint(x: px, y: py))
        }
    }

    /// Commits the final offset fraction ONCE when the user releases the mouse.
    private func finishPillDrag() {
        isDraggingPill = false
        guard let pillPanel else { return }
        let screen = targetScreen()
        let sFrame = screen.frame
        let pFrame = pillPanel.frame

        let newFraction: Double
        if appState.settings.edge.isHorizontal {
            guard sFrame.width > 100 else { return }
            newFraction = Double((pFrame.midX - sFrame.midX) / sFrame.width)
        } else {
            guard sFrame.height > 100 else { return }
            newFraction = Double((pFrame.midY - sFrame.midY) / sFrame.height)
        }

        suppressNextOffsetRelayout = true
        appState.settings.edgeOffsetFraction = min(0.48, max(-0.48, newFraction))
    }

    func layoutPillWindow(animated: Bool) {
        guard let pillPanel, let hosting = pillHostingView else { return }

        let screen = targetScreen()
        let frame = screen.frame
        // Measure exact macOS menu bar height on this display (e.g. 24-25pt on external displays, 32-37pt on notched MacBooks)
        let measuredBarHeight = frame.maxY - screen.visibleFrame.maxY
        let effectiveBarHeight = measuredBarHeight >= 20 ? measuredBarHeight : max(24, NSStatusBar.system.thickness)
        if abs(appState.menuBarHeight - effectiveBarHeight) > 0.5 {
            appState.menuBarHeight = effectiveBarHeight
        }

        hosting.invalidateIntrinsicContentSize()
        let fitting = hosting.fittingSize
        let width = max(64, ceil(fitting.width))
        let height: CGFloat
        if appState.settings.edge.isHorizontal {
            let targetH = appState.settings.pillShowMode == .compact && !appState.isHoveringPill && !appState.isHoveringPopover && !appState.isPopoverPinned
                ? 12
                : appState.settings.pillSize.pillHeight(forMenuBarHeight: effectiveBarHeight)
            height = round(targetH)
        } else {
            height = max(24, ceil(fitting.height))
        }

        let offset = CGFloat(appState.settings.edgeOffsetFraction)

        var originX: CGFloat
        var originY: CGFloat

        switch appState.settings.edge {
        case .top:
            let centerX = frame.midX + offset * frame.width
            originX = min(frame.maxX - width - 8, max(frame.minX + 8, centerX - width / 2))
            originY = frame.maxY - height
        case .bottom:
            let centerX = frame.midX + offset * frame.width
            originX = min(frame.maxX - width - 8, max(frame.minX + 8, centerX - width / 2))
            originY = frame.minY
        case .left:
            let centerY = frame.midY + offset * frame.height
            originX = frame.minX
            originY = min(frame.maxY - height - 32, max(frame.minY + 12, centerY - height / 2))
        case .right:
            let centerY = frame.midY + offset * frame.height
            originX = frame.maxX - width
            originY = min(frame.maxY - height - 32, max(frame.minY + 12, centerY - height / 2))
        }

        let targetRect = NSRect(x: round(originX), y: round(originY), width: width, height: height)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                pillPanel.animator().setFrame(targetRect, display: true)
            }
        } else {
            pillPanel.setFrame(targetRect, display: true)
        }
    }

    func layoutPopoverWindow(animated: Bool) {
        guard let popoverPanel, let pillPanel, let hosting = popoverHostingView else { return }

        let screen = targetScreen()
        let sFrame = screen.visibleFrame
        let pFrame = pillPanel.frame
        let gap: CGFloat = 8

        // Dynamically adapt maximum dropdown height to the active display's available vertical space
        let availableVertical: CGFloat
        switch appState.settings.edge {
        case .top:
            availableVertical = (pFrame.minY - gap) - (sFrame.minY + 16)
        case .bottom:
            availableVertical = (sFrame.maxY - 16) - (pFrame.maxY + gap)
        case .left, .right:
            availableVertical = sFrame.height - 28
        }
        let dynamicMaxHeight = max(420, floor(availableVertical))
        if abs(appState.maxPopoverHeight - dynamicMaxHeight) > 2 {
            appState.maxPopoverHeight = dynamicMaxHeight
        }

        hosting.invalidateIntrinsicContentSize()
        let fitting = hosting.fittingSize
        let width = max(436, ceil(fitting.width))
        let height = min(dynamicMaxHeight, max(160, ceil(fitting.height)))

        var x: CGFloat
        var y: CGFloat

        switch appState.settings.edge {
        case .top:
            x = pFrame.midX - width / 2
            y = pFrame.minY - height - gap
        case .bottom:
            x = pFrame.midX - width / 2
            y = pFrame.maxY + gap
        case .left:
            x = pFrame.maxX + gap
            y = pFrame.midY - height / 2
        case .right:
            x = pFrame.minX - width - gap
            y = pFrame.midY - height / 2
        }

        // Clamp safely within screen bounds
        x = min(sFrame.maxX - width - 10, max(sFrame.minX + 10, x))
        y = min(screen.frame.maxY - height - 10, max(sFrame.minY + 10, y))

        let targetRect = NSRect(x: round(x), y: round(y), width: width, height: height)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                popoverPanel.animator().setFrame(targetRect, display: true)
            }
        } else {
            popoverPanel.setFrame(targetRect, display: true)
        }
    }

    // MARK: - Menu Bar Icon (Optional, Configurable in General Settings)

    func updateMenuBarIcon() {
        if appState.settings.menuBarMode == .hidden {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
            return
        }

        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if let button = item.button {
                let image = NSImage(systemSymbolName: "gauge.with.dots.needle.67percent", accessibilityDescription: "AI Usage")
                image?.isTemplate = true
                button.image = image
            }
            let menu = NSMenu()
            menu.addItem(makeMenuItem(title: "Show Usage Card", action: #selector(menuShowUsageCard), keyEquivalent: ""))
            menu.addItem(makeMenuItem(title: "View History…", action: #selector(menuShowHistory), keyEquivalent: "h"))
            menu.addItem(makeMenuItem(title: "Refresh Now", action: #selector(menuRefreshNow), keyEquivalent: "r"))
            menu.addItem(NSMenuItem.separator())
            menu.addItem(makeMenuItem(title: "Centre Pill", action: #selector(menuCenterPill), keyEquivalent: ""))
            menu.addItem(makeMenuItem(title: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: ","))
            menu.addItem(NSMenuItem.separator())
            menu.addItem(makeMenuItem(title: "Quit AI Usage", action: #selector(menuQuit), keyEquivalent: "q"))
            item.menu = menu
            statusItem = item
        }
    }

    private func makeMenuItem(title: String, action: Selector, keyEquivalent: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    @objc private func menuShowUsageCard() {
        appState.popoverShowsHistory = false
        appState.isPopoverPinned = true
        showPopover()
    }

    @objc private func menuShowHistory() {
        showSettingsWindow(tab: .history)
    }

    @objc private func menuRefreshNow() {
        Task { await appState.refreshAll() }
    }

    @objc private func menuCenterPill() {
        appState.settings.edgeOffsetFraction = 0
        layoutPillWindow(animated: true)
    }

    @objc private func menuOpenSettings() {
        showSettingsWindow(tab: .accounts)
    }

    @objc private func menuQuit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Settings Window

    func showSettingsWindow(tab: SettingsTab = .accounts) {
        appState.selectedSettingsTab = tab
        hidePopover()

        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 610),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "AI Usage"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        window.contentView = NSHostingView(rootView: SettingsWindowView(appState: appState))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = window
    }
}
