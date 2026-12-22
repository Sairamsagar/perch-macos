import AppKit
import SwiftUI

/// Geometry lives in AppKit global points. Neither a display name nor its native
/// resolution identifies the user's selected scale, so use both auxiliary edges.
struct NotchLayout: Equatable {
    let screen:CGRect
    let camera:CGRect
    let scale:CGFloat
    let expanded:Bool
    let frame:CGRect
    let crown:CGFloat
    let shoulder:CGFloat
    let corner:CGFloat
    let gap:CGFloat
    let wing:CGFloat
    var attached:Bool { camera.height > 0 }
    var bodyHeight:CGFloat { frame.height-crown }
    var railWidth:CGFloat { frame.width >= 640 ? 132 : 124 }
    var dense:Bool {frame.width < 560 || bodyHeight < 425}
    init(on screen:NSScreen, expanded:Bool) {
        self.init(screen:screen.frame,scale:screen.backingScaleFactor,inset:screen.safeAreaInsets.top,
                  left:screen.auxiliaryTopLeftArea,right:screen.auxiliaryTopRightArea,expanded:expanded,
                  menuBarHeight:NSStatusBar.system.thickness)
    }
    init(screen:CGRect,scale:CGFloat,inset:CGFloat,left:CGRect?,right:CGRect?,expanded:Bool,menuBarHeight:CGFloat = 24) {
        let factor = max(1,scale)
        func aligned(_ v:CGFloat)->CGFloat { (v*factor).rounded()/factor }
        self.screen = screen;self.scale = factor;self.expanded = expanded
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
        let flare:CGFloat = mounted ? (expanded ? 14:9) : 0
        shoulder = flare
        corner = mounted ? (expanded ? 26:min(13,inset*0.4)):(expanded ? 23:14)
        let head = mounted ? aligned(inset) : (expanded ? 38:28)
        crown = head
        let space = mounted ? cut.width:0
        gap = space
        let side = expanded ? 142.0 : (mounted ? max(38,head+8):46)
        let panelWidth = min(634,max(558,(screen.width*0.38).rounded()))
        let panelHeight = min(548,max(488,(screen.height*0.505).rounded()))
        let desired = min(screen.width-12, expanded ? max(panelWidth+2*flare,space+2*(side+flare)) : space+2*(side+flare))
        // AppKit rounds an NSWindow origin to whole points, even on Retina.
        // Extend both wings equally to preserve the exact camera center.
        let alignedLeft = floor(cut.midX - desired/2)
        let w = min(screen.width-12,(cut.midX-alignedLeft)*2)
        let margin:CGFloat = mounted ? 0:menuBarHeight+4
        let h = expanded ? min(screen.height-margin-24,panelHeight) : head
        let x = aligned(max(screen.minX,min(screen.maxX-w,cut.midX-w/2)))
        let top = aligned(screen.maxY-margin)
        frame = CGRect(x:x,y:top-h,width:w,height:h)
        wing = (w-2*flare-space)/2
    }
    /// Representative logical resolutions for offline layout regression tests.
    static func fixture(_ width:CGFloat,_ height:CGFloat,_ gap:CGFloat,_ inset:CGFloat,_ scale:CGFloat = 2,expanded:Bool = true,origin:CGPoint = .zero)->Self {
        let screen = CGRect(origin:origin,size:CGSize(width:width,height:height))
        let side = (width-gap)/2
        let l = CGRect(x:screen.minX,y:screen.maxY-inset,width:side,height:inset)
        let r = CGRect(x:screen.maxX-side,y:screen.maxY-inset,width:side,height:inset)
        return Self(screen:screen,scale:scale,inset:inset,left:l,right:r,expanded:expanded)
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
