import AppKit
import SwiftUI

/// Geometry lives in AppKit global points. Neither a display name nor its native
/// resolution identifies the user's selected scale, so use both auxiliary edges.
struct NotchLayout: Equatable {
    let screen:CGRect
    /// Dragging, preview and panel must agree on the bounds, even with the Dock on the side.
    let usable:CGRect
    let camera:CGRect
    let scale:CGFloat
    let expanded:Bool
    let frame:CGRect
    let crown:CGFloat
    let shoulder:CGFloat
    let corner:CGFloat
    let gap:CGFloat
    let wing:CGFloat
    /// Extra room on the right for a row of agents, on a strip without a camera.
    let row:CGFloat
    /// The agents to the left of the camera. The rest of the row is on its right.
    let split:Int
    /// Set when the user placed this strip. The tray then grows from the strip.
    let anchor:StripAnchor?
    /// The untouched spot under the menu bar. Dropping a strip near it resets the position.
    let home:CGRect
    var attached:Bool { camera.height > 0 }
    var bodyHeight:CGFloat { frame.height-crown }
    var railWidth:CGFloat { frame.width >= 640 ? 132 : 124 }
    var dense:Bool {frame.width < 560 || bodyHeight < 425}
    static let edge:CGFloat = 4
    static func roaming(_ screen:CGRect)->CGRect {screen.insetBy(dx:edge,dy:edge)}
    /// Keep a panel around the strip and inside the display. It opens down from
    /// a strip in the upper half and up from one in the lower half. Every size
    /// uses this rule, so a larger panel always covers the smaller ones.
    static func surround(_ strip:CGRect,size:CGSize,in screen:CGRect)->CGRect {
        let room = roaming(screen)
        let x = max(room.minX,min(room.maxX-size.width,floor(strip.midX-size.width/2)))
        let desired = strip.midY >= screen.midY ? strip.maxY-size.height:strip.minY
        let y = max(room.minY,min(room.maxY-size.height,desired))
        return CGRect(origin:CGPoint(x:x,y:y),size:size)
    }
    static func place(_ size:CGSize,at anchor:StripAnchor,in screen:CGRect)->CGRect {
        let room = roaming(screen)
        return CGRect(x:(room.minX+(room.width-size.width)*anchor.x).rounded(),
                      y:(room.maxY-size.height-(room.height-size.height)*anchor.y).rounded(),
                      width:size.width,height:size.height)
    }
    static func anchor(for strip:CGRect,in screen:CGRect)->StripAnchor {
        let room = roaming(screen)
        return StripAnchor(x:(strip.minX-room.minX)/max(1,room.width-strip.width),
                           y:(room.maxY-strip.maxY)/max(1,room.height-strip.height))
    }
    init(on screen:NSScreen, expanded:Bool, anchor:StripAnchor? = nil, wide:Bool = false, row:StripRow = .none, size:PanelSize = .standard) {
        self.init(screen:screen.frame,scale:screen.backingScaleFactor,inset:screen.safeAreaInsets.top,
                  left:screen.auxiliaryTopLeftArea,right:screen.auxiliaryTopRightArea,expanded:expanded,
                  menuBarHeight:NSStatusBar.system.thickness,anchor:anchor,wide:wide,row:row,roomy:size == .larger,small:size == .smaller,visibleFrame:screen.visibleFrame)
    }
    init(screen full:CGRect,scale:CGFloat,inset:CGFloat,left:CGRect?,right:CGRect?,expanded:Bool,menuBarHeight:CGFloat = 24,anchor requested:StripAnchor? = nil,wide:Bool = false,row wanted:StripRow = .none,roomy:Bool = false,small:Bool = false,visibleFrame:CGRect? = nil) {
        let larger = roomy && inset == 0, lower = small && !roomy && inset == 0
        let visible = full.intersection(visibleFrame ?? full)
        let screen = larger && !visible.isEmpty ? visible:full
        usable = screen
        let factor = max(1,scale)
        func aligned(_ v:CGFloat)->CGFloat { (v*factor).rounded()/factor }
        self.screen = full;self.scale = factor;self.expanded = expanded
        let cut: CGRect
        if inset > 0, let l = left, let r = right, r.minX > l.maxX,
           l.maxX > screen.minX, r.minX < screen.maxX, r.minX-l.maxX < screen.width*0.5 {
            cut = CGRect(x:l.maxX,y:screen.maxY-inset,width:r.minX-l.maxX,height:inset)
        } else if inset > 0 {
            let estimated = min(screen.width*0.28,max(188,inset*6.25))
            cut = CGRect(x:screen.midX-estimated/2,y:screen.maxY-inset,width:estimated,height:inset)
        } else {cut = CGRect(x:screen.midX,y:screen.maxY,width:0,height:0)}
        camera = cut
        let mounted = cut.height>0
        // The camera fixes the strip on a MacBook display.
        anchor = mounted ? nil:requested
        let flare:CGFloat = mounted ? (expanded ? 14:9) : 0
        shoulder = flare
        corner = mounted ? (expanded ? 26:min(13,inset*0.4)):(expanded ? 23:14)
        let head = mounted ? aligned(inset) : (expanded ? 38:28)
        crown = head
        let space = mounted ? cut.width:0
        gap = space
        // Plan usage needs room for an icon and a percentage.
        let extra:CGFloat = wide ? 14:0
        let added = mounted ? 0:min(max(0,wanted.added(wide:wide)),max(0,screen.width*0.4))
        row = expanded ? 0:added
        split = mounted && !expanded ? wanted.left:0
        // Beside a camera the row replaces the single limit, so its room isn't needed as well.
        let side = expanded ? 142.0 : mounted ? max(38,head+8)+(split > 0 ? wanted.side:extra):46+extra
        // The smaller tray is mostly lower. A page is still as wide as on the smallest MacBook scale.
        let panelWidth = lower ? 558:larger ? min(900,max(720,(screen.width*0.48).rounded())):min(634,max(558,(screen.width*0.38).rounded()))
        let panelHeight = lower ? 430:larger ? min(800,max(628,(screen.height*0.72).rounded())):min(548,max(488,(screen.height*0.505).rounded()))
        let desired = min(screen.width-12, expanded ? max(panelWidth+2*flare,space+2*(side+flare)) : space+2*(side+flare)+added)
        // AppKit rounds an NSWindow origin to whole points, even on Retina.
        // Extend both wings equally to preserve the exact camera center.
        let alignedLeft = floor(cut.midX - desired/2)
        let w = min(screen.width-12,(cut.midX-alignedLeft)*2)
        let margin:CGFloat = mounted ? 0:max(0,menuBarHeight-(full.maxY-screen.maxY))+4
        let h = expanded ? min(screen.height-margin-24,panelHeight) : head
        let x = aligned(max(screen.minX,min(screen.maxX-w,cut.midX-w/2)))
        let top = aligned(screen.maxY-margin)
        home = CGRect(x:x,y:top-h,width:w,height:h)
        if !mounted, let requested {
            let strip = Self.place(CGSize(width:2*(46+extra)+added,height:28),at:requested,in:screen)
            frame = expanded ? Self.surround(strip,size:CGSize(width:w,height:h),in:screen):strip
        } else {
            frame = home
        }
        wing = (w-2*flare-space-row)/2
    }
    /// Representative logical resolutions for offline layout regression tests.
    static func fixture(_ width:CGFloat,_ height:CGFloat,_ gap:CGFloat,_ inset:CGFloat,_ scale:CGFloat = 2,expanded:Bool = true,origin:CGPoint = .zero,anchor:StripAnchor? = nil,wide:Bool = false,row:StripRow = .none,roomy:Bool = false,small:Bool = false,visibleFrame:CGRect? = nil)->Self {
        let screen = CGRect(origin:origin,size:CGSize(width:width,height:height))
        let side = (width-gap)/2
        let l = CGRect(x:screen.minX,y:screen.maxY-inset,width:side,height:inset)
        let r = CGRect(x:screen.maxX-side,y:screen.maxY-inset,width:side,height:inset)
        return Self(screen:screen,scale:scale,inset:inset,left:l,right:r,expanded:expanded,anchor:anchor,wide:wide,row:row,roomy:roomy,small:small,visibleFrame:visibleFrame)
    }
}

/// Negative radii at the two top corners join the menu bar at a tangent.
struct IslandShape:Shape {
    let shoulder:CGFloat
    let radius:CGFloat
    func path(in box:CGRect)->Path {
        if shoulder == 0 {return RoundedRectangle(cornerRadius:radius,style:.continuous).path(in:box)}
        let f = shoulder,l = box.minX+f,r = box.maxX-f,b = box.maxY,t = box.minY
        let c = min(radius,box.height-f)
        var p = Path()
        p.move(to:CGPoint(x:box.minX,y:t))
        p.addCurve(to:CGPoint(x:l,y:t+f),control1:CGPoint(x:l-f*0.26,y:t),control2:CGPoint(x:l,y:t+f*0.26))
        p.addLine(to:CGPoint(x:l,y:b-c))
        p.addCurve(to:CGPoint(x:l+c,y:b),control1:CGPoint(x:l,y:b-c*0.34),control2:CGPoint(x:l+c*0.34,y:b))
        p.addLine(to:CGPoint(x:r-c,y:b))
        p.addCurve(to:CGPoint(x:r,y:b-c),control1:CGPoint(x:r-c*0.34,y:b),control2:CGPoint(x:r,y:b-c*0.34))
        p.addLine(to:CGPoint(x:r,y:t+f))
        p.addCurve(to:CGPoint(x:box.maxX,y:t),control1:CGPoint(x:r,y:t+f*0.26),control2:CGPoint(x:r+f*0.26,y:t))
        p.closeSubpath()
        return p
    }
}
