import Foundation
import AppKit
import QuartzCore

// MARK: - Helper: Active Screen under Cursor

private func activeScreenForOverlay() -> NSScreen {
    let mouse = NSEvent.mouseLocation
    for screen in NSScreen.screens where screen.frame.contains(mouse) {
        return screen
    }
    return NSScreen.main ?? NSScreen.screens.first!
}

private func makeFloatingPanel(size: NSSize) -> NSPanel {
    let panel = NSPanel(
        contentRect: NSRect(origin: .zero, size: size),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    panel.level = .statusBar
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    panel.isReleasedWhenClosed = false
    return panel
}

// MARK: - HUD (Volume / Brightness / Keyboard Level Pill)

final class HUD {
    static let shared = HUD()

    private let panelSize = NSSize(width: 244, height: 66)
    private var window: NSPanel?
    private var iconView: NSImageView?
    private var titleLabel: NSTextField?
    private var percentLabel: NSTextField?
    private var barTrack: NSView?
    private var barFill: NSView?
    private var hideWork: DispatchWorkItem?
    private var currentSymbol: String = ""

    private struct PendingHUDState {
        let symbol: String
        let level: Float
        let title: String
        let subtitle: String?
        let isMuted: Bool
        let isUnavailable: Bool
    }

    private let stateLock = NSLock()
    private var pendingState: PendingHUDState?
    private var renderScheduled = false

    private init() {}

    func show(
        symbol: String,
        level: Float,
        title: String,
        subtitle: String? = nil,
        isMuted: Bool = false,
        isUnavailable: Bool = false
    ) {
        // Coalesce rapid 120Hz touch updates so only the latest frame renders on main thread
        stateLock.lock()
        pendingState = PendingHUDState(
            symbol: symbol,
            level: level,
            title: title,
            subtitle: subtitle,
            isMuted: isMuted,
            isUnavailable: isUnavailable
        )
        let shouldDispatch = !renderScheduled
        if shouldDispatch { renderScheduled = true }
        stateLock.unlock()

        if shouldDispatch {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.stateLock.lock()
                let state = self.pendingState
                self.pendingState = nil
                self.renderScheduled = false
                self.stateLock.unlock()
                if let s = state {
                    self.showOnMain(
                        symbol: s.symbol,
                        level: s.level,
                        title: s.title,
                        subtitle: s.subtitle,
                        isMuted: s.isMuted,
                        isUnavailable: s.isUnavailable
                    )
                }
            }
        }
    }

    private func ensureWindow() {
        guard window == nil else { return }

        let panel = makeFloatingPanel(size: panelSize)

        let vfx = NSVisualEffectView(frame: NSRect(origin: .zero, size: panelSize))
        vfx.material = .hudWindow
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        vfx.wantsLayer = true
        vfx.layer?.cornerRadius = 18
        vfx.layer?.masksToBounds = true
        vfx.layer?.borderWidth = 0.75
        vfx.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        let icon = NSImageView(frame: NSRect(x: 16, y: 17, width: 32, height: 32))
        icon.imageScaling = .scaleProportionallyDown
        icon.contentTintColor = .labelColor
        vfx.addSubview(icon)

        let title = NSTextField(labelWithString: "")
        title.frame = NSRect(x: 56, y: 36, width: 126, height: 18)
        title.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        title.textColor = .labelColor
        title.lineBreakMode = .byTruncatingTail
        vfx.addSubview(title)

        let pct = NSTextField(labelWithString: "0%")
        pct.frame = NSRect(x: 184, y: 35, width: 46, height: 19)
        pct.alignment = .right
        pct.font = NSFont(name: "DIN Alternate Bold", size: 13) ?? NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        pct.textColor = .secondaryLabelColor
        vfx.addSubview(pct)

        let track = NSView(frame: NSRect(x: 56, y: 18, width: 172, height: 8))
        track.wantsLayer = true
        track.layer?.cornerRadius = 4
        track.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
        vfx.addSubview(track)

        let fill = NSView(frame: NSRect(x: 0, y: 0, width: 0, height: 8))
        fill.wantsLayer = true
        fill.layer?.cornerRadius = 4
        fill.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.92).cgColor
        track.addSubview(fill)

        panel.contentView = vfx
        panel.alphaValue = 0

        self.window = panel
        self.iconView = icon
        self.titleLabel = title
        self.percentLabel = pct
        self.barTrack = track
        self.barFill = fill
    }

    private func showOnMain(
        symbol: String,
        level: Float,
        title: String,
        subtitle: String?,
        isMuted: Bool,
        isUnavailable: Bool
    ) {
        ensureWindow()
        guard let panel = window else { return }

        if symbol != currentSymbol {
            currentSymbol = symbol
            let cfg = NSImage.SymbolConfiguration(pointSize: 21, weight: .semibold)
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?.withSymbolConfiguration(cfg)
            iconView?.image = img
        }

        iconView?.contentTintColor = (isMuted || isUnavailable) ? .secondaryLabelColor : .labelColor
        titleLabel?.stringValue = subtitle ?? title

        let clamped = max(0, min(1, level))
        if isUnavailable {
            percentLabel?.stringValue = "—"
        } else if isMuted {
            percentLabel?.stringValue = L10n.menuMuted
        } else {
            percentLabel?.stringValue = "\(Int(round(clamped * 100)))%"
        }

        if let track = barTrack, let fill = barFill {
            let targetW = isUnavailable ? 0 : track.bounds.width * CGFloat(clamped)
            fill.frame = NSRect(x: 0, y: 0, width: max(0, targetW), height: track.bounds.height)
            fill.layer?.backgroundColor = (isMuted ? NSColor.secondaryLabelColor : NSColor.labelColor.withAlphaComponent(0.92)).cgColor
        }

        // Position near bottom center of screen under cursor
        let screen = activeScreenForOverlay()
        let vf = screen.visibleFrame
        let origin = NSPoint(
            x: round(vf.midX - panelSize.width / 2),
            y: round(vf.minY + 84)
        )
        panel.setFrameOrigin(origin)

        if !panel.isVisible || panel.alphaValue < 0.99 {
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                panel.animator().alphaValue = 1.0
            }
        }

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let panel = self?.window else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                if panel.alphaValue <= 0.01 {
                    panel.orderOut(nil)
                    self?.iconView?.image = nil
                }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.15, execute: work)
    }
}

// MARK: - EdgeOverlay ("Show Edge Zones" Visual Guide)

final class EdgeOverlay {
    static let shared = EdgeOverlay()

    private let panelSize = NSSize(width: 390, height: 280)
    private var window: NSPanel?
    private var padView: PadView?

    private init() {
        NotificationCenter.default.addObserver(
            forName: Settings.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncVisibilityAndRedraw()
        }
    }

    func syncVisibilityAndRedraw() {
        if Settings.shared.showEdgeZonesOverlay {
            show()
        } else {
            hide()
        }
    }

    func show() {
        if window == nil {
            let panel = makeFloatingPanel(size: panelSize)

            let vfx = NSVisualEffectView(frame: NSRect(origin: .zero, size: panelSize))
            vfx.material = .hudWindow
            vfx.blendingMode = .behindWindow
            vfx.state = .active
            vfx.wantsLayer = true
            vfx.layer?.cornerRadius = 22
            vfx.layer?.masksToBounds = true
            vfx.layer?.borderWidth = 0.75
            vfx.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

            let pad = PadView(frame: NSRect(origin: .zero, size: panelSize))
            vfx.addSubview(pad)

            panel.contentView = vfx
            panel.alphaValue = 0
            self.window = panel
            self.padView = pad
        }

        padView?.needsDisplay = true
        guard let panel = window else { return }

        let screen = activeScreenForOverlay()
        let vf = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(
            x: round(vf.midX - panelSize.width / 2),
            y: round(vf.midY - panelSize.height / 2)
        ))
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1.0
        }
    }

    func hide() {
        guard let panel = window else { return }
        if !panel.isVisible {
            window = nil
            padView = nil
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            panel.orderOut(nil)
            if !Settings.shared.showEdgeZonesOverlay {
                self?.window = nil
                self?.padView = nil
            }
        })
    }

    private final class PadView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            let s = Settings.shared

            // Header title
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.labelColor
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor
            ]

            let titleStr = L10n.zoneOverlayTitle as NSString
            let titleSize = titleStr.size(withAttributes: titleAttrs)
            titleStr.draw(at: NSPoint(x: (bounds.width - titleSize.width) / 2, y: bounds.height - 30), withAttributes: titleAttrs)

            let subStr = L10n.zoneOverlaySub as NSString
            let subSize = subStr.size(withAttributes: subAttrs)
            subStr.draw(at: NSPoint(x: (bounds.width - subSize.width) / 2, y: 12), withAttributes: subAttrs)

            // Trackpad surface rect
            let padRect = NSRect(x: 34, y: 40, width: bounds.width - 68, height: bounds.height - 84)
            let padPath = NSBezierPath(roundedRect: padRect, xRadius: 16, yRadius: 16)
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            padPath.fill()
            NSColor.labelColor.withAlphaComponent(0.24).setStroke()
            padPath.lineWidth = 1.25
            padPath.stroke()

            let wFrac = CGFloat(s.edgeWidth.normalizedWidth)
            let sideW = max(18, padRect.width * wFrac)
            let horzH = max(18, padRect.height * wFrac)
            let inset: CGFloat = 6

            let sideBottomY = padRect.minY + padRect.height * 0.06
            let sideHeight = s.bottomQuarterOnly ? padRect.height * 0.25 : padRect.height * 0.88

            let rightIsBri = s.swapSides
            let volColor = NSColor.systemBlue
            let briColor = NSColor.systemOrange
            let kbColor = NSColor.systemPurple
            let appColor = NSColor.systemGreen

            // Right edge
            let rightEnabled = rightIsBri ? s.brightnessEnabled : s.volumeEnabled
            if rightEnabled {
                let r = NSRect(x: padRect.maxX - sideW - inset, y: sideBottomY, width: sideW, height: sideHeight)
                drawZone(r, color: rightIsBri ? briColor : volColor, label: rightIsBri ? "☀︎" : "🔊")
            }

            // Left edge
            let leftEnabled = rightIsBri ? s.volumeEnabled : s.brightnessEnabled
            if leftEnabled {
                let r = NSRect(x: padRect.minX + inset, y: sideBottomY, width: sideW, height: sideHeight)
                drawZone(r, color: rightIsBri ? volColor : briColor, label: rightIsBri ? "🔊" : "☀︎")
            }

            // Top edge (Keyboard)
            if s.keyboardEnabled {
                let r = NSRect(x: padRect.minX + padRect.width * 0.12, y: padRect.maxY - horzH - inset, width: padRect.width * 0.76, height: horzH)
                drawZone(r, color: kbColor, label: "⌨︎ \(L10n.menuKeyboard)")
            }

            // Bottom edge (App Switcher)
            if s.appSwitchEnabled {
                let r = NSRect(x: padRect.minX + padRect.width * 0.14, y: padRect.minY + inset, width: padRect.width * 0.72, height: horzH)
                drawZone(r, color: appColor, label: "⇄ \(L10n.appSwitchTitle)")
            }
        }

        private func drawZone(_ rect: NSRect, color: NSColor, label: String) {
            let path = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
            color.withAlphaComponent(0.32).setFill()
            path.fill()
            color.withAlphaComponent(0.85).setStroke()
            path.lineWidth = 1.25
            path.stroke()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let s = label as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: NSPoint(x: rect.midX - sz.width / 2, y: rect.midY - sz.height / 2), withAttributes: attrs)
        }
    }
}

// MARK: - FlickToast (Bottom-Edge Flick App Pill)

final class FlickToast {
    static let shared = FlickToast()

    private var window: NSPanel?
    private var iconView: NSImageView?
    private var nameLabel: NSTextField?
    private var arrowLabel: NSTextField?
    private var hideWork: DispatchWorkItem?

    private init() {}

    func show(app: NSRunningApplication, forward: Bool) {
        let panelSize = NSSize(width: 230, height: 48)
        if window == nil {
            let panel = makeFloatingPanel(size: panelSize)
            let vfx = NSVisualEffectView(frame: NSRect(origin: .zero, size: panelSize))
            vfx.material = .hudWindow
            vfx.blendingMode = .behindWindow
            vfx.state = .active
            vfx.wantsLayer = true
            vfx.layer?.cornerRadius = 24
            vfx.layer?.masksToBounds = true
            vfx.layer?.borderWidth = 0.75
            vfx.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

            let icon = NSImageView(frame: NSRect(x: 12, y: 10, width: 28, height: 28))
            icon.imageScaling = .scaleProportionallyUpOrDown
            vfx.addSubview(icon)

            let name = NSTextField(labelWithString: "")
            name.frame = NSRect(x: 48, y: 15, width: 146, height: 18)
            name.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            name.textColor = .labelColor
            name.lineBreakMode = .byTruncatingTail
            vfx.addSubview(name)

            let arrow = NSTextField(labelWithString: "→")
            arrow.frame = NSRect(x: 196, y: 14, width: 22, height: 20)
            arrow.alignment = .center
            arrow.font = NSFont.systemFont(ofSize: 14, weight: .bold)
            arrow.textColor = .secondaryLabelColor
            vfx.addSubview(arrow)

            panel.contentView = vfx
            panel.alphaValue = 0
            self.window = panel
            self.iconView = icon
            self.nameLabel = name
            self.arrowLabel = arrow
        }

        iconView?.image = app.icon
        nameLabel?.stringValue = app.localizedName ?? "App"
        arrowLabel?.stringValue = forward ? "→" : "←"

        guard let panel = window else { return }
        let screen = activeScreenForOverlay()
        let vf = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(
            x: round(vf.midX - panelSize.width / 2),
            y: round(vf.minY + 86)
        ))
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1.0
        }

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let panel = self?.window else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                if panel.alphaValue <= 0.01 {
                    panel.orderOut(nil)
                    self?.iconView?.image = nil
                }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95, execute: work)
    }
}

// MARK: - SwitcherOverlay (Interactive Double-Tap App Switcher Carousel)

final class SwitcherOverlay {
    static let shared = SwitcherOverlay()

    private var window: NSPanel?
    private var switcherView: SwitcherView?

    private init() {}

    func show(apps: [NSRunningApplication], selectedIndex: Int) {
        let maxVisible = min(apps.count, 7)
        let width = max(290, CGFloat(maxVisible) * 76 + 56)
        let size = NSSize(width: width, height: 136)

        if window == nil {
            let panel = makeFloatingPanel(size: size)
            let vfx = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
            vfx.material = .hudWindow
            vfx.blendingMode = .behindWindow
            vfx.state = .active
            vfx.wantsLayer = true
            vfx.layer?.cornerRadius = 24
            vfx.layer?.masksToBounds = true
            vfx.layer?.borderWidth = 0.75
            vfx.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

            let view = SwitcherView(frame: NSRect(origin: .zero, size: size))
            vfx.addSubview(view)
            panel.contentView = vfx
            panel.alphaValue = 0

            self.window = panel
            self.switcherView = view
        }

        guard let panel = window, let view = switcherView else { return }
        panel.setContentSize(size)
        panel.contentView?.frame = NSRect(origin: .zero, size: size)
        view.frame = NSRect(origin: .zero, size: size)
        view.configure(apps: apps, selected: selectedIndex)

        let screen = activeScreenForOverlay()
        let vf = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(
            x: round(vf.midX - size.width / 2),
            y: round(vf.midY - size.height / 2)
        ))
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 1.0
        }
    }

    func updateSelection(_ index: Int) {
        switcherView?.setSelected(index)
    }

    func bump(atEnd: Bool) {
        switcherView?.bump(atEnd: atEnd)
    }

    func hide() {
        guard let panel = window else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            panel.orderOut(nil)
            self?.switcherView?.releaseResources()
        })
    }

    private final class SwitcherView: NSView {
        private var apps: [NSRunningApplication] = []
        private var selected: Int = 0

        private let clipLayer = CALayer()
        private let stripLayer = CALayer()
        private let ringLayer = CALayer()
        private let fadeMask = CAGradientLayer()
        private var iconLayers: [CALayer] = []

        private let nameLabel = NSTextField(labelWithString: "")
        private let hintLabel = NSTextField(labelWithString: "")

        private let cellW: CGFloat = 74
        private let logoSize: CGFloat = 52

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            setupLayers()
        }

        required init?(coder: NSCoder) { fatalError() }

        private func setupLayers() {
            layer?.addSublayer(clipLayer)
            clipLayer.addSublayer(stripLayer)

            ringLayer.cornerRadius = 15
            ringLayer.borderWidth = 2.0
            ringLayer.borderColor = NSColor.controlAccentColor.cgColor
            ringLayer.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
            stripLayer.addSublayer(ringLayer)

            fadeMask.startPoint = CGPoint(x: 0, y: 0.5)
            fadeMask.endPoint = CGPoint(x: 1, y: 0.5)
            fadeMask.colors = [
                NSColor.clear.cgColor,
                NSColor.black.cgColor,
                NSColor.black.cgColor,
                NSColor.clear.cgColor
            ]
            fadeMask.locations = [0.0, 0.08, 0.92, 1.0]
            clipLayer.mask = fadeMask

            nameLabel.alignment = .center
            nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            nameLabel.textColor = .labelColor
            nameLabel.lineBreakMode = .byTruncatingTail
            addSubview(nameLabel)

            hintLabel.alignment = .center
            hintLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
            hintLabel.textColor = .secondaryLabelColor
            addSubview(hintLabel)
        }

        func configure(apps: [NSRunningApplication], selected: Int) {
            self.apps = apps
            self.selected = max(0, min(apps.count - 1, selected))

            for l in iconLayers { l.removeFromSuperlayer() }
            iconLayers.removeAll()

            let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            for (i, app) in apps.enumerated() {
                let l = CALayer()
                l.contentsScale = scale
                l.contentsGravity = .resizeAspect
                if let img = app.icon {
                    l.contents = img.layerContents(forContentsScale: scale)
                }
                l.frame = CGRect(
                    x: CGFloat(i) * cellW + (cellW - logoSize) / 2,
                    y: (76 - logoSize) / 2,
                    width: logoSize,
                    height: logoSize
                )
                stripLayer.addSublayer(l)
                iconLayers.append(l)
            }

            hintLabel.stringValue = L10n.switcherHint
            layoutContent(animated: false)
        }

        func setSelected(_ index: Int) {
            selected = max(0, min(apps.count - 1, index))
            layoutContent(animated: true)
        }

        func releaseResources() {
            apps.removeAll()
            for l in iconLayers { l.removeFromSuperlayer() }
            iconLayers.removeAll()
        }

        func bump(atEnd: Bool) {
            let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
            let dir: CGFloat = atEnd ? -8 : 8
            anim.values = [0, dir, -dir * 0.4, 0]
            anim.keyTimes = [0, 0.35, 0.72, 1.0]
            anim.duration = 0.22
            stripLayer.add(anim, forKey: "bump")
        }

        private func layoutContent(animated: Bool) {
            let clipRect = CGRect(x: 16, y: 46, width: bounds.width - 32, height: 76)
            clipLayer.frame = clipRect
            fadeMask.frame = clipLayer.bounds

            nameLabel.frame = NSRect(x: 18, y: 26, width: bounds.width - 36, height: 18)
            hintLabel.frame = NSRect(x: 18, y: 10, width: bounds.width - 36, height: 14)

            if selected >= 0 && selected < apps.count {
                nameLabel.stringValue = apps[selected].localizedName ?? "App"
            }

            let totalW = CGFloat(apps.count) * cellW
            let selectedCenterX = CGFloat(selected) * cellW + cellW / 2
            let targetStripX: CGFloat
            if totalW <= clipRect.width {
                targetStripX = (clipRect.width - totalW) / 2
            } else {
                let raw = clipRect.width / 2 - selectedCenterX
                targetStripX = min(14, max(clipRect.width - totalW - 14, raw))
            }

            let ringRect = CGRect(
                x: CGFloat(selected) * cellW + 5,
                y: 6,
                width: cellW - 10,
                height: 64
            )

            CATransaction.begin()
            CATransaction.setDisableActions(!animated)
            CATransaction.setAnimationDuration(0.16)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            stripLayer.frame = CGRect(x: targetStripX, y: 0, width: totalW, height: clipRect.height)
            ringLayer.frame = ringRect
            CATransaction.commit()
        }
    }
}
