import AppKit
import SwiftUI

/// Finds the message to jump to among those shown.
enum PromptJump {
    /// `mine` marks the user's own messages. `from` is the one at the top edge, and `inside` says that its beginning is already scrolled away.
    static func target(_ mine: [Bool],from: Int?,inside: Bool,forward: Bool) -> Int? {
        forward ? mine.indices.first { mine[$0] && $0 > (from ?? -1) }:mine.indices.last { mine[$0] && ($0 < (from ?? mine.count) || inside && $0 == from) }
    }
    /// Which row is at the top edge, from where the rows on screen begin.
    static func top(_ ids: [String],_ tops: [String:CGFloat]) -> (index: Int,inside: Bool)? {
        let known = ids.indices.filter { tops[ids[$0]] != nil }
        guard let index = known.last(where:{ tops[ids[$0]]! <= 8 }) ?? known.first else {return nil}
        return (index,tops[ids[index]]! < -8)
    }
    /// True for forward, false for back, nil when the keys mean something else.
    static func key(_ code: UInt16,_ flags: NSEvent.ModifierFlags,writing: Bool) -> Bool? {
        guard !writing,flags.intersection([.command,.shift,.control,.option]) == .option else {return nil}
        return code == 125 ? true:code == 126 ? false:nil
    }
}

/// Where a list is scrolled to. Keeps it there when something arrives below, if asked to.
@MainActor @Observable final class ScrollPlace {
    private(set) var atBottom = true
    /// Something arrived that hasn't been scrolled to.
    private(set) var fresh = false
    private(set) var holding = false
    @ObservationIgnored private weak var scroll: NSScrollView?
    @ObservationIgnored private var held: CGFloat?
    @ObservationIgnored private var live = false
    @ObservationIgnored private var due = false
    @ObservationIgnored private var round = 0
    @ObservationIgnored private var aimed: (id: String,y: CGFloat?,until: Date)?
    /// Where each row on screen begins, below the top edge.
    @ObservationIgnored var tops = [String:CGFloat]()

    static func nearEnd(_ y: CGFloat,_ height: CGFloat,_ content: CGFloat) -> Bool { y+height >= content-24 }

    func attach(_ view: NSScrollView) {scroll = view;live = false;settle()}
    /// Call just before the new content is shown.
    func arrived() {
        round += 1
        let now = round
        fresh = true;holding = true
        if held == nil,!live {held = scroll?.contentView.bounds.origin.y}
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [weak self] in if self?.round == now {self?.release()} }
    }
    func release() {round += 1;holding = false;held = nil;settle()}
    func reset() {round += 1;fresh = false;holding = false;held = nil;aimed = nil;tops = [:]}
    /// The user scrolls by hand, which always wins.
    func scrolling(_ on: Bool) {live = on;if on {held = nil;aimed = nil}}
    /// A jump that may end before the row reaches the top, because the list ends there.
    func aim(_ id: String) {release();aimed = (id,scroll?.contentView.bounds.origin.y,Date(timeIntervalSinceNow:0.5))}
    func reading(_ ids: [String]) -> (index: Int,inside: Bool)? {
        if let aimed,let index = ids.firstIndex(of:aimed.id) {
            let y = scroll?.contentView.bounds.origin.y
            if Date() < aimed.until || y == aimed.y || abs((y ?? 0)-(aimed.y ?? 0)) < 2 {return (index,false)}
        }
        return PromptJump.top(ids,tops)
    }
    func moved() {
        guard !due else {return}
        due = true
        DispatchQueue.main.async { [weak self] in self?.due = false;self?.settle() }
    }
    func settle() {
        guard let scroll,let page = scroll.documentView else {return}
        let clip = scroll.contentView
        if holding,!live,let held {
            let y = min(held,max(0,page.frame.height-clip.bounds.height))
            if abs(clip.bounds.origin.y-y) > 0.5 {
                clip.scroll(to:NSPoint(x:clip.bounds.origin.x,y:y))
                scroll.reflectScrolledClipView(clip)
            }
        }
        let y = clip.bounds.origin.y, low = Self.nearEnd(y,clip.bounds.height,page.frame.height)
        if let until = aimed?.until,Date() < until {aimed?.y = y}
        if atBottom != low {atBottom = low}
        if low,fresh,!holding {fresh = false}
    }
}

/// Sits behind a list's content and tells its place about every movement.
private struct ScrollProbe: NSViewRepresentable {
    let place: ScrollPlace
    final class Probe: NSView {
        var place: ScrollPlace?
        private weak var watched: NSScrollView?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {super.viewDidMoveToWindow();find()}
        func find() {
            guard window != nil,let scroll = enclosingScrollView,scroll !== watched,let page = scroll.documentView else {return}
            let center = NotificationCenter.default
            center.removeObserver(self)
            watched = scroll
            scroll.contentView.postsBoundsChangedNotifications = true
            page.postsFrameChangedNotifications = true
            center.addObserver(self,selector:#selector(moved),name:NSView.boundsDidChangeNotification,object:scroll.contentView)
            center.addObserver(self,selector:#selector(moved),name:NSView.frameDidChangeNotification,object:page)
            center.addObserver(self,selector:#selector(began),name:NSScrollView.willStartLiveScrollNotification,object:scroll)
            center.addObserver(self,selector:#selector(ended),name:NSScrollView.didEndLiveScrollNotification,object:scroll)
            place?.attach(scroll)
        }
        @objc private func moved() {place?.moved()}
        @objc private func began() {place?.scrolling(true)}
        @objc private func ended() {place?.scrolling(false)}
    }
    func makeNSView(context: Context) -> Probe {let view = Probe();view.place = place;return view}
    func updateNSView(_ view: Probe,context: Context) {
        view.place = place
        DispatchQueue.main.async { [weak view] in view?.find() }
    }
}

private struct StartsAt: ViewModifier {
    let place: ScrollPlace
    let anchor: UnitPoint
    func body(content: Content) -> some View {
        if #available(macOS 15,*) {
            content.defaultScrollAnchor(anchor).defaultScrollAnchor(place.holding ? .top:anchor,for:.sizeChanges)
        } else {content.defaultScrollAnchor(anchor)}
    }
}
extension View {
    /// For the content of a scroll view.
    func reports(to place: ScrollPlace) -> some View { background(ScrollProbe(place:place)) }
    /// For the scroll view itself.
    func starts(at anchor: UnitPoint,_ place: ScrollPlace) -> some View { modifier(StartsAt(place:place,anchor:anchor)) }
}

struct NewBelow: View {
    let place: ScrollPlace
    let action: ()->Void
    var body: some View {
        if place.fresh && !place.atBottom {
            Button {place.release();action()} label:{Label("New messages",systemImage:"arrow.down")}.buttonStyle(Press(primary:true)).fixedSize()
                .shadow(color:.black.opacity(0.5),radius:6,y:2).padding(.bottom,8).help("Go to the newest")
        }
    }
}

/// Option-Up and Option-Down while no text field has the keys.
struct PromptKeys: NSViewRepresentable {
    /// Returns whether it used the key.
    let press: (Bool)->Bool
    final class Watcher: NSView {
        var press: ((Bool)->Bool)?
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else {return}
            monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self,let window,event.window === window,window.isKeyWindow,
                      let forward = PromptJump.key(event.keyCode,event.modifierFlags,writing:(window.firstResponder as? NSText)?.isEditable == true),
                      self.press?(forward) == true else {return event}
                return nil
            }
        }
        func stop() {if let monitor {NSEvent.removeMonitor(monitor)};monitor = nil}
    }
    func makeNSView(context: Context) -> Watcher {let view = Watcher();view.press = press;return view}
    func updateNSView(_ view: Watcher,context: Context) {view.press = press}
    static func dismantleNSView(_ view: Watcher,coordinator: ()) {view.stop()}
}
