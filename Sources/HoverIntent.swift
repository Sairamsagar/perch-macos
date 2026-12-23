import AppKit

/// Dwell and leave are separate, cancellable intents. Tracking is confined to
/// Quindeo's window. We never need a global mouse-move tap or Accessibility access.
final class HoverIntent {
    var enterDelay:()->Double = {0.5}
    static let leaveDelay = 0.21
    private var pending:Timer?
    private var desired:Bool?
    private var blocked = false
    private var serial = 0
    var pointer:()->CGPoint = {NSEvent.mouseLocation}
    var buttonsDown:()->Bool = {NSEvent.pressedMouseButtons != 0}
    var changed:(Bool)->Void = {_ in}
    private(set) var peeking = false
    var frame:CGRect = .zero
    var peekFrame:CGRect = .zero
    func cancel(suppressUntilExit:Bool = false) {
        serial += 1;pending?.invalidate();pending = nil;desired = nil
        blocked = suppressUntilExit && contains(frame)
        peeking = false
    }
    private func contains(_ bounds:CGRect)->Bool {
        let p = pointer()
        // macOS can report the exact upper screen edge as the cursor hotspot.
        return p.x >= bounds.minX && p.x < bounds.maxX && p.y >= bounds.minY && p.y <= bounds.maxY
    }
    func track() {
        let inside = contains(peeking ? peekFrame:frame)
        if !inside {blocked = false}
        let wants = inside && !blocked && (peeking || !buttonsDown())
        if desired == wants {return}
        pending?.invalidate();pending = nil;serial += 1;desired = nil
        guard wants != peeking else {return}
        desired = wants
        let token = serial
        let work = Timer(timeInterval:wants ? enterDelay():Self.leaveDelay,repeats:false) { [weak self] _ in
            guard let self, self.serial == token else {return}
            self.desired = nil;self.pending = nil
            let present = self.contains(self.peeking ? self.peekFrame:self.frame)
            guard wants == present, !wants || !self.buttonsDown() else {return}
            self.peeking = wants
            self.changed(wants)
        }
        pending = work
        RunLoop.main.add(work,forMode:.common)
    }
}
