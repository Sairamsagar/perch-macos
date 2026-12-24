import AppKit

/// The page the phone opens. Everything an agent or project wrote is set as text, never as HTML.
enum PhonePage {
    typealias Files = [String:(type: String,text: String)]
    /// Empty when a script is missing, so that phone access says so instead of serving a blank page.
    static var files = load(from:folder) ?? [:]
    /// The scripts are files of their own so that the security scan can read them. Only the tests take them from the source folder.
    static var folder: URL {
        #if QUINDEO_TEST
        URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Assets/Phone")
        #else
        Bundle.main.resourceURL!.appendingPathComponent("Assets/Phone")
        #endif
    }
    static func load(from folder: URL) -> Files? {
        func script(_ name: String) -> String? {
            guard let text = try? String(contentsOf:folder.appendingPathComponent(name),encoding:.utf8),!text.isEmpty else {return nil}
            return text
        }
        guard let page = script("app.js"),let worker = script("sw.js") else {return nil}
        return ["/":("text/html; charset=utf-8",html),"/app.css":("text/css; charset=utf-8",css),"/app.js":("text/javascript; charset=utf-8",page),
                "/sw.js":("text/javascript; charset=utf-8",worker),"/manifest.webmanifest":("application/manifest+json",manifest)]
    }
    static let icon: Data = {
        let size = 512
        guard let image = NSApp?.applicationIconImage ?? NSImage(named:NSImage.applicationIconName),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else {return Data()}
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
        image.draw(in:NSRect(x:0,y:0,width:size,height:size))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using:.png,properties:[:]) ?? Data()
    }()
    static let manifest = ##"{"name":"Quindeo","short_name":"Quindeo","start_url":"/","scope":"/","display":"standalone","background_color":"#0b0c0e","theme_color":"#0b0c0e","icons":[{"src":"/icon.png","sizes":"512x512","type":"image/png"}]}"##
    static let html = ##"""
    <!doctype html>
    <html lang="en"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
    <meta name="theme-color" content="#0b0c0e"><title>Quindeo</title>
    <link rel="manifest" href="/manifest.webmanifest"><link rel="apple-touch-icon" href="/icon.png"><link rel="icon" href="/icon.png">
    <link rel="stylesheet" href="/app.css"></head>
    <body><header><h1>Quindeo</h1><span id="link" role="status"></span></header><main id="main" aria-live="polite"></main><script src="/app.js"></script></body></html>
    """##
    static let css = ##"""
    :root{color-scheme:dark;--bg:#0b0c0e;--card:#17191d;--line:#2a2d33;--ink:#f3f4f6;--muted:#a3a8b1;--mint:#5ee0b0;--amber:#f5b14c;--red:#ff7b72}
    *{box-sizing:border-box}[hidden]{display:none!important}
    body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.45 -apple-system,system-ui,sans-serif;padding:env(safe-area-inset-top) 16px calc(24px + env(safe-area-inset-bottom));-webkit-text-size-adjust:100%}
    header{display:flex;align-items:baseline;justify-content:space-between;padding:14px 0 6px}h1{font-size:22px;margin:0}#link{color:var(--amber);font-size:13px}
    main{max-width:640px;margin:0 auto}h2{font-size:13px;color:var(--muted);font-weight:600;margin:22px 0 8px}
    .card{background:var(--card);border:1px solid var(--line);border-radius:16px;padding:14px;margin:0 0 10px}.need{border-color:var(--amber)}
    .top{display:flex;justify-content:space-between;gap:10px;font-size:13px;color:var(--muted)}.top b{color:var(--ink);font-size:15px;overflow-wrap:anywhere}
    .needs{color:var(--amber);white-space:nowrap}.working{color:var(--mint);white-space:nowrap}
    .name{font-size:17px;font-weight:650;margin:8px 0 2px;overflow-wrap:anywhere}.place{font-size:12px;color:var(--muted);overflow-wrap:anywhere}
    pre{background:#0f1114;border-radius:10px;padding:10px;margin:10px 0;font:12px/1.5 ui-monospace,Menlo,monospace;white-space:pre-wrap;overflow-wrap:anywhere;max-height:46vh;overflow:auto}
    .add{color:var(--mint)}.del{color:var(--red)}.gap{color:var(--muted)}
    .text{white-space:pre-wrap;overflow-wrap:anywhere;margin:10px 0 0}.title{margin:4px 0 0;color:#d5d8dd;overflow:hidden;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical}
    .row{display:flex;gap:10px;margin-top:12px}button{font:inherit;font-weight:600;color:var(--ink);background:#262a30;border:0;border-radius:12px;min-height:46px;padding:0 16px;flex:1}
    button.go{background:var(--mint);color:#06281c}button.quiet{background:none;color:var(--mint);flex:none;padding:0 4px}button:disabled{opacity:.45}
    button.open{display:block;width:100%;text-align:left;background:none;padding:0;min-height:0;font-weight:400}
    input,textarea{width:100%;font:inherit;color:var(--ink);background:#0f1114;border:1px solid var(--line);border-radius:12px;padding:11px;margin-top:10px}textarea{min-height:76px;resize:vertical}
    label{display:flex;gap:10px;align-items:center;min-height:44px}label input{width:20px;height:20px;margin:0;accent-color:var(--mint)}
    .hint{color:var(--muted);font-size:14px}.warn{color:var(--amber);font-size:14px}.code{font:600 24px ui-monospace,Menlo,monospace;letter-spacing:3px;text-align:center;text-transform:uppercase}
    :focus-visible{outline:2px solid var(--mint);outline-offset:2px}
    """##
}
