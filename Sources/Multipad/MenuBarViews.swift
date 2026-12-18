import Foundation
import AppKit

// MARK: - Brand Graphics

enum Brand {
    /// Monochrome template icon for the macOS menu bar
    static func statusBarIcon(paused: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            let alpha: CGFloat = paused ? 0.42 : 1.0
            NSColor.black.withAlphaComponent(alpha).setStroke()
            NSColor.black.withAlphaComponent(alpha).setFill()

            // Rounded trackpad frame
            let outer = NSRect(x: 1.5, y: 3.0, width: 15.0, height: 12.0)
            let framePath = NSBezierPath(roundedRect: outer, xRadius: 3.0, yRadius: 3.0)
            framePath.lineWidth = 1.35
            framePath.stroke()

            // Left edge bar (brightness)
            let leftBar = NSBezierPath(roundedRect: NSRect(x: 3.4, y: 5.2, width: 1.8, height: 7.6), xRadius: 0.9, yRadius: 0.9)
            leftBar.fill()

            // Right edge bar (volume)
            let rightBar = NSBezierPath(roundedRect: NSRect(x: 12.8, y: 5.2, width: 1.8, height: 7.6), xRadius: 0.9, yRadius: 0.9)
            rightBar.fill()

            // Top edge bar (keyboard)
            let topBar = NSBezierPath(roundedRect: NSRect(x: 6.4, y: 11.4, width: 5.2, height: 1.5), xRadius: 0.75, yRadius: 0.75)
            topBar.fill()

            return true
        }
        img.isTemplate = true
        return img
    }
}

// MARK: - MenuTitleView (Header with Master Switch)

final class MenuTitleView: NSView {
    private let titleLabel = NSTextField(labelWithString: L10n.appName)
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let masterSwitch = NSSwitch()
    private let iconBadge = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 252, height: 48))
        setupUI()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupUI() {
        iconBadge.frame = NSRect(x: 14, y: 10, width: 28, height: 28)
        iconBadge.wantsLayer = true
        iconBadge.layer?.cornerRadius = 7
        iconBadge.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
        addSubview(iconBadge)

        let iv = NSImageView(frame: NSRect(x: 5, y: 5, width: 18, height: 18))
        iv.image = Brand.statusBarIcon(paused: false)
        iv.contentTintColor = .controlAccentColor
        iconBadge.addSubview(iv)

        titleLabel.frame = NSRect(x: 50, y: 23, width: 132, height: 17)
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        addSubview(titleLabel)

        subtitleLabel.frame = NSRect(x: 50, y: 8, width: 132, height: 14)
        subtitleLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        addSubview(subtitleLabel)

        masterSwitch.controlSize = .small
        masterSwitch.sizeToFit()
        masterSwitch.frame.origin = NSPoint(x: bounds.width - masterSwitch.frame.width - 14, y: 14)
        masterSwitch.target = self
        masterSwitch.action = #selector(toggleChanged)
        addSubview(masterSwitch)
    }

    func refresh() {
        let on = Settings.shared.enabled
        masterSwitch.state = on ? .on : .off
        subtitleLabel.stringValue = on ? L10n.menuActive : L10n.menuPaused
        subtitleLabel.textColor = on ? .systemGreen : .secondaryLabelColor
    }

    @objc private func toggleChanged() {
        Settings.shared.enabled = (masterSwitch.state == .on)
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if !masterSwitch.frame.insetBy(dx: -8, dy: -8).contains(pt) {
            enclosingMenuItem?.menu?.cancelTracking()
            SettingsWindow.shared.show()
        }
    }
}

// MARK: - LevelBar & MenuHeaderView (Live Volume + Brightness Levels)

final class LevelBar: NSView {
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "")
    private let trackView = NSView()
    private let fillView = NSView()
    private let tintColor: NSColor

    init(frame: NSRect, tint: NSColor) {
        self.tintColor = tint
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        iconView.frame = NSRect(x: 0, y: 7, width: 18, height: 18)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.contentTintColor = tintColor
        addSubview(iconView)

        nameLabel.frame = NSRect(x: 24, y: 16, width: 144, height: 14)
        nameLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        addSubview(nameLabel)

        valueLabel.frame = NSRect(x: 170, y: 16, width: 54, height: 14)
        valueLabel.alignment = .right
        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        valueLabel.textColor = .secondaryLabelColor
        addSubview(valueLabel)

        trackView.frame = NSRect(x: 24, y: 6, width: 200, height: 5)
        trackView.wantsLayer = true
        trackView.layer?.cornerRadius = 2.5
        trackView.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
        addSubview(trackView)

        fillView.frame = NSRect(x: 0, y: 0, width: 0, height: 5)
        fillView.wantsLayer = true
        fillView.layer?.cornerRadius = 2.5
        fillView.layer?.backgroundColor = tintColor.cgColor
        trackView.addSubview(fillView)
    }

    func update(symbol: String, title: String, value: Float?, muted: Bool = false) {
        let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?.withSymbolConfiguration(cfg)
        iconView.contentTintColor = muted ? .secondaryLabelColor : tintColor
        nameLabel.stringValue = title

        if let v = value {
            let c = max(0, min(1, v))
            valueLabel.stringValue = muted ? L10n.menuMuted : "\(Int(round(c * 100)))%"
            fillView.frame = NSRect(x: 0, y: 0, width: muted ? 0 : trackView.bounds.width * CGFloat(c), height: 5)
        } else {
            valueLabel.stringValue = "—"
            fillView.frame = NSRect(x: 0, y: 0, width: 0, height: 5)
        }
    }
}

final class MenuHeaderView: NSView {
    private let volumeBar: LevelBar
    private let brightnessBar: LevelBar

    override init(frame frameRect: NSRect) {
        let r = NSRect(x: 0, y: 0, width: 252, height: 70)
        volumeBar = LevelBar(frame: NSRect(x: 14, y: 36, width: 224, height: 30), tint: .systemBlue)
        brightnessBar = LevelBar(frame: NSRect(x: 14, y: 4, width: 224, height: 30), tint: .systemOrange)
        super.init(frame: r)
        addSubview(volumeBar)
        addSubview(brightnessBar)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        let vol = VolumeController.shared.getVolume()
        let muted = VolumeController.shared.isMuted()
        let volSym = VolumeController.shared.symbol(for: vol, muted: muted)
        volumeBar.update(symbol: volSym, title: VolumeController.shared.currentOutputName, value: vol, muted: muted)

        let disp = BrightnessController.shared.displayUnderCursor()
        let bri = BrightnessController.shared.getBrightness(for: disp.id)
        brightnessBar.update(symbol: "sun.max.fill", title: disp.name, value: bri)
    }
}

// MARK: - ToggleTile & MenuTilesView (4 Quick Edge Toggles)

final class ToggleTile: NSView {
    private let iconView = NSImageView()
    private let labelField = NSTextField(labelWithString: "")
    private let accentColor: NSColor
    private let onClick: () -> Void
    private var isOn: Bool = false

    init(frame: NSRect, symbol: String, title: String, color: NSColor, onClick: @escaping () -> Void) {
        self.accentColor = color
        self.onClick = onClick
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 9

        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        iconView.frame = NSRect(x: 10, y: (frame.height - 18) / 2, width: 18, height: 18)
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?.withSymbolConfiguration(cfg)
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        labelField.frame = NSRect(x: 33, y: (frame.height - 15) / 2, width: frame.width - 40, height: 15)
        labelField.stringValue = title
        labelField.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        labelField.lineBreakMode = .byTruncatingTail
        addSubview(labelField)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setActive(_ active: Bool, title: String) {
        isOn = active
        labelField.stringValue = title
        if active {
            layer?.backgroundColor = accentColor.withAlphaComponent(0.18).cgColor
            layer?.borderWidth = 1.0
            layer?.borderColor = accentColor.withAlphaComponent(0.45).cgColor
            iconView.contentTintColor = accentColor
            labelField.textColor = .labelColor
        } else {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
            layer?.borderWidth = 0.75
            layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
            iconView.contentTintColor = .secondaryLabelColor
            labelField.textColor = .secondaryLabelColor
        }
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if bounds.contains(pt) {
            onClick()
        }
    }
}

final class MenuTilesView: NSView {
    private var volTile: ToggleTile!
    private var briTile: ToggleTile!
    private var kbTile: ToggleTile!
    private var appTile: ToggleTile!

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 252, height: 84))
        setupTiles()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupTiles() {
        let tileW: CGFloat = 108
        let tileH: CGFloat = 34
        let gap: CGFloat = 8

        volTile = ToggleTile(
            frame: NSRect(x: 14, y: tileH + gap + 6, width: tileW, height: tileH),
            symbol: "speaker.wave.2.fill",
            title: L10n.menuVolume,
            color: .systemBlue
        ) { [weak self] in
            Settings.shared.volumeEnabled.toggle()
            self?.refresh()
        }

        briTile = ToggleTile(
            frame: NSRect(x: 14 + tileW + gap, y: tileH + gap + 6, width: tileW, height: tileH),
            symbol: "sun.max.fill",
            title: L10n.menuBrightness,
            color: .systemOrange
        ) { [weak self] in
            Settings.shared.brightnessEnabled.toggle()
            self?.refresh()
        }

        kbTile = ToggleTile(
            frame: NSRect(x: 14, y: 6, width: tileW, height: tileH),
            symbol: "keyboard",
            title: L10n.menuKeyboard,
            color: .systemPurple
        ) { [weak self] in
            Settings.shared.keyboardEnabled.toggle()
            self?.refresh()
        }

        appTile = ToggleTile(
            frame: NSRect(x: 14 + tileW + gap, y: 6, width: tileW, height: tileH),
            symbol: "rectangle.stack",
            title: L10n.menuAppSwitch,
            color: .systemGreen
        ) { [weak self] in
            Settings.shared.appSwitchEnabled.toggle()
            self?.refresh()
        }

        addSubview(volTile)
        addSubview(briTile)
        addSubview(kbTile)
        addSubview(appTile)
    }

    func refresh() {
        let s = Settings.shared
        volTile.setActive(s.volumeEnabled, title: L10n.menuVolume)
        briTile.setActive(s.brightnessEnabled, title: L10n.menuBrightness)
        kbTile.setActive(s.keyboardEnabled, title: L10n.menuKeyboard)
        appTile.setActive(s.appSwitchEnabled, title: L10n.menuAppSwitch)
    }
}
