import AppKit
import SwiftUI

/// A plain transparent window lets the system sample the desktop behind the glass.
/// A standard NSPopover would add its own material beneath the Liquid Glass layer.
@MainActor
final class Surface: NSPanel {
    let host: NSHostingView<Panel>
    // Match the public material's curvature at the outer compositing boundary.
    static let radius: CGFloat = 23
    let clip = NSView()
    private var shapeRevision = 0
    private var top: CGFloat = 0
    private var center: CGFloat = 0
    private var screenBounds: NSRect = .zero
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(model: Model) {
        host = NSHostingView(rootView: Panel(model:model))
        super.init(contentRect: NSRect(x:0,y:0,width:Panel.width(model.strings.language),height:182),
                   styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        title = "SleepBar"
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        hidesOnDeactivate = false
        collectionBehavior = [.transient,.moveToActiveSpace,.fullScreenAuxiliary,.ignoresCycle]
        animationBehavior = .none
        host.sizingOptions = [.intrinsicContentSize]
        host.translatesAutoresizingMaskIntoConstraints = false
        let surface: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = Self.radius
            glass.contentView = host
            surface = glass
        } else {
            let blur = NSVisualEffectView()
            blur.material = .popover
            blur.state = .active
            blur.blendingMode = .behindWindow
            blur.addSubview(host)
            surface = blur
        }
        clip.wantsLayer = true
        clip.layer?.cornerCurve = .continuous
        clip.layer?.cornerRadius = Self.radius
        clip.layer?.maskedCorners = [.layerMinXMinYCorner,.layerMaxXMinYCorner,
                                     .layerMinXMaxYCorner,.layerMaxXMaxYCorner]
        clip.layer?.masksToBounds = true
        contentView = clip
        surface.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(surface)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo:clip.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo:clip.trailingAnchor),
            surface.topAnchor.constraint(equalTo:clip.topAnchor),
            surface.bottomAnchor.constraint(equalTo:clip.bottomAnchor),
            host.leadingAnchor.constraint(equalTo:surface.leadingAnchor),
            host.trailingAnchor.constraint(equalTo:surface.trailingAnchor),
            host.topAnchor.constraint(equalTo:surface.topAnchor),
            host.bottomAnchor.constraint(equalTo:surface.bottomAnchor)
        ])
    }
    func present(at button:NSStatusBarButton) {
        guard let anchor = button.window, let screen = anchor.screen ?? NSScreen.main else { return }
        let rect = anchor.convertToScreen(button.convert(button.bounds,to:nil))
        screenBounds = screen.visibleFrame
        // AppKit may leave the status item's window offscreen until the first layout.
        let located = rect.midY > screen.frame.maxY - 70 && rect.midY <= screen.frame.maxY &&
            rect.midX >= screen.frame.minX && rect.midX <= screen.frame.maxX
        let menuBarBottom = screen.frame.maxY - NSStatusBar.system.thickness
        top = min(screenBounds.maxY, located ? rect.minY : menuBarBottom) - 6
        center = located ? rect.midX : screenBounds.maxX - Panel.width(host.rootView.model.strings.language) / 2 - 12
        fit()
        makeKeyAndOrderFront(nil)
        refreshOutline()
    }
    private func refreshOutline() {
        shapeRevision += 1
        let revision = shapeRevision
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isVisible, self.shapeRevision == revision else { return }
            self.clip.layoutSubtreeIfNeeded()
            self.invalidateShadow()
        }
    }
    func fit() {
        guard screenBounds.width > 0 else { return }
        let width = Panel.width(host.rootView.model.strings.language)
        let height = ceil(host.fittingSize.height)
        guard height.isFinite, height > 0 else { return }
        let x = min(max(center-width/2,screenBounds.minX+5),screenBounds.maxX-width-5)
        let next = NSRect(x:round(x), y:max(screenBounds.minY+5,top-height), width:width, height:height)
        if next != frame {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            setFrame(next,display:false)
            clip.layoutSubtreeIfNeeded()
            displayIfNeeded()
            CATransaction.commit()
            refreshOutline()
        }
        contentView?.layoutSubtreeIfNeeded()
    }
    override func orderOut(_ sender:Any?) {
        super.orderOut(sender)
        host.rootView.model.stopListing()
    }
    override func cancelOperation(_ sender:Any?) {
        if !host.rootView.model.busy { orderOut(nil) }
    }
}
