import AppKit
import SwiftUI
import QuartzCore

/// All three hosts retain their final dimensions. A composited mask reveals the
/// expanded content without re-laying out text or stretching a screenshot.
private final class Surface:NSView {
    override var isFlipped:Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer = true
        autoresizesSubviews = false
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder:NSCoder) {nil}
}

private final class HoverViewport:NSView {
    override var isFlipped:Bool { true }
    var track:(()->Void)?
    override func mouseEntered(with event:NSEvent) {track?()}
    override func mouseExited(with event:NSEvent) {track?()}
    override func mouseMoved(with event:NSEvent) {track?()}
    func installTracking() {
        autoresizesSubviews = false
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved],owner:self,userInfo:nil))
    }
}

/// The expanded dashboard moves between displays as one hosting view. Its
/// navigation, editor and scroll state belong to the app, not to a monitor.
final class ExpandedTray {
    @Observable fileprivate final class Geometry {
        var layout: NotchLayout
        init(_ layout: NotchLayout) { self.layout = layout }
    }
    private struct Content: View {
        let store: Store
        let geometry: Geometry
        let playback: TrayPlayback
        var body: some View { Panel(store:store,layout:geometry.layout,playback:playback) }
    }

    private let store: Store
    private let playback = TrayPlayback()
    private var host: NSHostingView<Content>?
    private var geometry: Geometry?

    init(store: Store) { self.store = store }

    func mount(in container: NSView, layout: NotchLayout) {
        if host?.superview === container { return }
        if let geometry {
            if geometry.layout != layout {geometry.layout = layout}
        } else {
            let geometry = Geometry(layout)
            self.geometry = geometry
            let view = NSHostingView(rootView:Content(store:store,geometry:geometry,playback:playback))
            view.sizingOptions = []
            host = view
        }
        guard let host else {return}
        host.removeFromSuperview()
        host.frame = container.bounds
        container.addSubview(host)
    }

    func setVisible(_ visible: Bool, in container: NSView) {
        guard host?.superview === container else {return}
        if !visible {playback.setAgeUpdates(false)}
        if visible != playback.visible {playback.visible = visible}
    }

    func releaseIfHidden(in container: NSView) {
        guard host?.superview === container, !playback.visible else {return}
        host?.removeFromSuperview()
        host = nil
        geometry = nil
    }
}

final class PanelMotion {
    enum Mode:Int {case compact, peek, open}
    private let viewport = HoverViewport(frame:.zero)
    private let glance = Surface(frame:.zero)
    private let playback = PeekPlayback()
    private let peek:PeekLayout
    private let peekPath:CGPath
    private(set) var current = Mode.compact
    private(set) var destination = Mode.compact
    let hover = HoverIntent()
    var settled:Bool {current == .open}
    /// Called when the panel has finished shrinking back to the strip.
    var collapsed:()->Void = {}
    /// Opens the whole panel after a hover, if the user wants that. False shows the preview.
    var hovered:()->Bool = {false}

    private let window:NSPanel
    private let reduceMotion:()->Bool
    private let large:NotchLayout
    private let small:NotchLayout
    private let stage = Surface(frame:.zero)
    private let full = Surface(frame:.zero)
    private let strip = Surface(frame:.zero)
    private let outline = CAShapeLayer()
    private var generation = 0
    private(set) var moving = false
    private let largePath:CGPath
    private let smallPath:CGPath
    private let smallInStage:CGRect
    private let store:Store
    private let expandedTray: ExpandedTray
    private var memoryPressure: DispatchSourceMemoryPressure?

    convenience init(window:NSPanel,store:Store,screen:NSScreen,
                     reduceMotion:@escaping()->Bool = {NSWorkspace.shared.accessibilityDisplayShouldReduceMotion}) {
        self.init(window:window,store:store,large:NotchLayout(on:screen,expanded:true,wide:store.stripIsWide,row:store.stripRow),
                  small:NotchLayout(on:screen,expanded:false,wide:store.stripIsWide,row:store.stripRow),tray:ExpandedTray(store:store),reduceMotion:reduceMotion)
        prewarm()
    }

    init(window:NSPanel,store:Store,large a:NotchLayout,small b:NotchLayout,tray:ExpandedTray,
         reduceMotion:@escaping()->Bool = {NSWorkspace.shared.accessibilityDisplayShouldReduceMotion}) {
        self.reduceMotion = reduceMotion
        expandedTray = tray
        let rect = CGRect(x:b.frame.minX-a.frame.minX,y:a.frame.maxY-b.frame.maxY,width:b.frame.width,height:b.frame.height)
        let layout = PeekLayout(b)
        peek = layout
        let rectPeek = CGRect(x:layout.frame.minX-a.frame.minX,y:a.frame.maxY-layout.frame.maxY,width:layout.frame.width,height:layout.frame.height)
        peekPath = IslandShape(shoulder:layout.shoulder,radius:layout.radius).path(in:rectPeek).cgPath
        self.store = store;self.window = window;large = a;small = b
        smallInStage = rect
        largePath = IslandShape(shoulder:a.shoulder,radius:a.corner).path(in:CGRect(origin:.zero,size:a.frame.size)).cgPath
        smallPath = IslandShape(shoulder:b.shoulder,radius:b.corner).path(in:rect).cgPath
        full.frame = CGRect(origin:.zero,size:a.frame.size)
        Self.install(store:store,layout:b,in:strip)
        let mini = NSHostingView(rootView:Peek(store:store,layout:layout,playback:playback))
        mini.sizingOptions = []
        glance.frame = rectPeek
        mini.frame = glance.bounds
        glance.addSubview(mini)
        strip.setFrameOrigin(rect.origin)
        stage.frame = CGRect(origin:.zero,size:a.frame.size)
        stage.addSubview(full);stage.addSubview(glance);stage.addSubview(strip)
        viewport.installTracking()
        viewport.addSubview(stage)
        hover.frame = b.frame
        hover.peekFrame = layout.frame
        hover.enterDelay = { [weak store] in store?.hoverDelay ?? 0.5 }
        hover.changed = { [weak self] show in
            guard let self,self.destination != .open else {return}
            if show,self.hovered() {return}
            self.transition(show ? .peek:.compact,animated:true)
        }
        viewport.track = { [weak self] in
            guard let self,self.destination != .open,self.store.peekEnabled else {return}
            #if QUINDEO_MOTION
            self.observeTracking?(self.window.frame.contains(NSEvent.mouseLocation))
            #endif
            self.hover.track()
        }
        window.acceptsMouseMovedEvents = true
        window.animationBehavior = .none
        window.contentView = viewport
        outline.fillColor = NSColor.black.cgColor
        stage.layer?.backgroundColor = NSColor.black.cgColor
        settle(.compact)
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask:[.warning,.critical],queue:.main)
        pressure.setEventHandler { [weak self] in
            self?.releaseHiddenTray()
        }
        pressure.resume()
        memoryPressure = pressure
    }

    deinit { memoryPressure?.cancel() }

    private func releaseHiddenTray() {
        guard destination != .open, current != .open, !moving, store.screen == .home else { return }
        expandedTray.releaseIfHidden(in:full)
    }

    func prewarm() { expandedTray.mount(in:full,layout:large) }

    func retire() {
        hover.cancel()
        playback.setVisible(false)
        expandedTray.setVisible(false,in:full)
        generation += 1
        window.orderOut(nil)
    }

    private static func install(store:Store,layout:NotchLayout,in container:NSView) {
        let host = NSHostingView(rootView:Panel(store:store,layout:layout))
        host.sizingOptions = []
        container.frame = NSRect(origin:.zero,size:layout.frame.size)
        host.frame = container.bounds
        container.addSubview(host)
    }

    private func path(_ mode:Mode)->CGPath {
        switch mode {case .open:return largePath;case .peek:return peekPath;case .compact:return smallPath}
    }
    private func position(_ mode:Mode) {
        var rect:CGRect
        switch mode {case .open:rect = large.frame;case .peek:rect = peek.frame;case .compact:rect = small.frame}
        #if QUINDEO_MOTION
        rect = rect.offsetBy(dx:testOffset.x,dy:testOffset.y)
        #endif
        if window.frame != rect {window.setFrame(rect,display:false)}
        // Keep every path in one coordinate system fixed to the open tray, even
        // when a rapid click promotes a half-open peek into the main panel.
        var tray = large.frame
        #if QUINDEO_MOTION
        tray = tray.offsetBy(dx:testOffset.x,dy:testOffset.y)
        #endif
        stage.setFrameOrigin(CGPoint(x:tray.minX-rect.minX,y:rect.maxY-tray.maxY))
    }
    private func settle(_ mode:Mode) {
        moving = false;current = mode
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outline.removeAllAnimations()
        for (view,visible) in [(full,mode == .open),(strip,mode == .compact),(glance,mode == .peek)] {
            view.layer?.removeAnimation(forKey:"reveal")
            view.isHidden = !visible
            view.alphaValue = visible ? 1:0
        }
        stage.layer?.mask = nil
        stage.layer?.backgroundColor = NSColor.clear.cgColor
        position(mode)
        window.hasShadow = mode != .compact
        window.invalidateShadow()
        CATransaction.commit()
        if mode == .peek && hover.peeking {hover.track()}
        if mode == .compact {collapsed()}
    }
    func show(_ expanded:Bool,animated:Bool = true) {
        hover.cancel(suppressUntilExit:!expanded)
        transition(expanded ? .open:.compact,animated:animated)
    }
    /// Open the preview without a hover. It closes by itself unless the pointer is on it.
    func announce(for seconds:Double) {
        guard destination == .compact else {return}
        transition(.peek,animated:true)
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds) { [weak self] in
            guard let self,self.destination == .peek,!self.hover.peeking else {return}
            self.transition(.compact,animated:true)
        }
    }
    /// Read the presentation path before changing the target. Old completions
    /// cannot shrink a panel that the user has reopened.
    private func transition(_ mode:Mode,animated:Bool) {
        let previousTarget = destination
        destination = mode
        generation += 1
        let serial = generation
        if mode == .open { prewarm() }
        expandedTray.setVisible(mode == .open,in:full)
        playback.setVisible(mode == .peek)
        guard animated,!reduceMotion(),window.isVisible,moving || current != mode else {
            settle(mode)
            if !window.isVisible {window.orderFrontRegardless()}
            return
        }
        let previous = moving ? outline.presentation()?.path ?? outline.path : nil
        let start = previous ?? path(current)
        let end = path(mode)
        let opening = mode != .compact
        let duration:Double = mode == .open ? 0.31 : mode == .peek ? 0.255 : previousTarget == .peek ? 0.20:0.23
        let easing = opening ? CAMediaTimingFunction(controlPoints:0.20,0.84,0.22,1) :
                               CAMediaTimingFunction(controlPoints:0.35,0.04,0.24,1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            guard let self,self.generation == serial else {return}
            self.settle(mode)
        }
        moving = true
        if mode == .open || window.frame.width > peek.frame.width {position(.open)}
        else {position(.peek)}
        stage.layer?.backgroundColor = NSColor.black.cgColor
        outline.frame = stage.bounds
        outline.path = end
        stage.layer?.mask = outline
        let reveal = CABasicAnimation(keyPath:"path")
        reveal.fromValue = start;reveal.toValue = end;reveal.duration = duration;reveal.timingFunction = easing
        outline.add(reveal,forKey:"outline")
        for (view,kind) in [(full,Mode.open),(strip,Mode.compact),(glance,Mode.peek)] {
            let visible = kind == mode
            guard visible || !view.isHidden else {continue}
            view.isHidden = false
            fade(view,visible:visible,duration:visible ? duration*0.76:duration*0.40)
        }
        CATransaction.commit()
    }
    private func fade(_ surface:NSView,visible:Bool,duration:Double) {
        guard let layer = surface.layer else {return}
        let animation = CABasicAnimation(keyPath:"opacity")
        animation.fromValue = layer.presentation()?.opacity ?? layer.opacity
        surface.alphaValue = visible ? 1:0
        animation.toValue = visible ? 1.0:0.0
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name:visible ? .easeInEaseOut:.easeOut)
        layer.add(animation,forKey:"reveal")
    }
    #if QUINDEO_MOTION
    private var testOffset = CGPoint.zero
    var observeTracking:((Bool)->Void)?
    @discardableResult
    func placeForTest(underPointer:Bool) -> Bool {
        guard let display = NSScreen.screens.first(where: { $0.frame == small.screen }) else {return false}
        let allowed = display.visibleFrame.intersection(display.frame.insetBy(dx:24,dy:96))
        if !underPointer && !peek.frame.contains(NSEvent.mouseLocation) {
            testOffset = .zero
        } else {
            let pointer = NSEvent.mouseLocation
            let distance = small.frame.width/2-26
            let required = CommandLine.arguments.contains("--live-click") ? large.frame:peek.frame
            let offsets = [-distance,distance].map { shift in
                CGPoint(x:round(pointer.x+shift-small.frame.midX),y:round(pointer.y-small.frame.midY))
            }
            guard underPointer,let offset = offsets.first(where: {
                allowed.contains(required.offsetBy(dx:$0.x,dy:$0.y))
            }) else {return false}
            testOffset = offset
        }
        hover.frame = small.frame.offsetBy(dx:testOffset.x,dy:testOffset.y)
        hover.peekFrame = peek.frame.offsetBy(dx:testOffset.x,dy:testOffset.y)
        position(current)
        return true
    }
    func freezeMidway() {
        show(true,animated:false)
        let w = min(large.frame.width,426)
        let rect = CGRect(x:(large.frame.width-w)/2,y:0,width:w,height:198)
        outline.frame = stage.bounds
        outline.path = IslandShape(shoulder:small.shoulder,radius:19).path(in:rect).cgPath
        stage.layer?.mask = outline
    }
    func testTracking() {viewport.track?()}
    func testPeek() {transition(.peek,animated:true)}
    var pathBounds:CGRect? {outline.presentation()?.path?.boundingBoxOfPath}
    var stageFlipped:Bool {stage.layer?.isGeometryFlipped ?? false}
    var maskFlipped:Bool {outline.isGeometryFlipped}
    #endif
}
