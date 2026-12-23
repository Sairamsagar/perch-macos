import AppKit

/// The page the phone opens. Everything an agent or project wrote is set as text, never as HTML.
enum PhonePage {
    static let files: [String:(type: String,text: String)] = [
        "/":("text/html; charset=utf-8",html),"/app.css":("text/css; charset=utf-8",css),"/app.js":("text/javascript; charset=utf-8",script),
        "/sw.js":("text/javascript; charset=utf-8",worker),"/manifest.webmanifest":("application/manifest+json",manifest)
    ]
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
    static let script = ##"""
    'use strict';
    const main=document.getElementById('main'),link=document.getElementById('link');
    let state=null,version='',open='',busy=false,failures=0,timer=0,waiting=false,shownIds='',steady=0;
    const drafts={};
    const standalone=matchMedia('(display-mode: standalone)').matches||navigator.standalone===true;
    const apple=/iPhone|iPad/.test(navigator.userAgent)||(navigator.platform==='MacIntel'&&navigator.maxTouchPoints>1);
    function el(tag,props,...kids){const e=document.createElement(tag);for(const k in props||{}){if(k==='on')e.addEventListener('click',props.on);else if(k==='class')e.className=props[k];else e[k]=props[k]}
      for(const k of kids.flat())if(k!==null&&k!==undefined&&k!==false)e.append(k);return e}
    async function call(path,body){
      const r=await fetch(path,body===undefined?{credentials:'same-origin'}:{method:'POST',credentials:'same-origin',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
      if(r.status===204)return null;
      const data=await r.json().catch(()=>({}));
      if(!r.ok){const e=new Error(data.error||'Something went wrong.');e.status=r.status;throw e}
      if(path.startsWith('/api/state'))version=r.headers.get('X-Version')||'';
      return data}
    async function load(){
      clearTimeout(timer);
      if(!document.hidden){
        try{const next=await call('/api/state?v='+version);failures=0;link.textContent='';if(next){state=next;draw()}}
        catch(e){if(e.status===401){state=null;version='';pairing();return}
          if(e.status){main.replaceChildren(el('p',{class:'warn',textContent:e.message}));version=''}else{failures++;link.textContent='Can’t reach your Mac'}}}
      timer=setTimeout(load,Math.min(30000,3000*Math.pow(2,failures)))}
    // Coming back must not clear a code being typed.
    document.addEventListener('visibilitychange',()=>{if(!document.hidden&&!main.querySelector('.code'))load()});
    function name(){return apple?(/iPad/.test(navigator.userAgent)?'iPad':'iPhone'):/Android/.test(navigator.userAgent)?'Android phone':'Browser'}
    function pairing(message){
      const given=location.hash.slice(1);
      const code=el('input',{class:'code',autocomplete:'off',autocapitalize:'characters',spellcheck:false,maxLength:9,value:given,ariaLabel:'Pairing code'});
      const note=el('p',{class:'warn',textContent:message||''});
      const button=el('button',{class:'go',textContent:'Pair this phone',on:async()=>{button.disabled=true;
        try{await call('/api/pair',{code:code.value,name:name()});history.replaceState(null,'','/');load()}
        catch(e){note.textContent=e.message;button.disabled=false}}});
      main.replaceChildren(el('div',{class:'card'},el('div',{class:'name',textContent:'Pair this phone'}),
        el('p',{class:'hint',textContent:'Type the code shown in Quindeo’s settings on your Mac.'}),
        apple&&!standalone&&el('p',{class:'hint',textContent:'For alerts, first tap Share, then Add to Home Screen, and pair from the Quindeo icon.'}),code,note,el('div',{class:'row'},button)))}
    function ago(t){const s=Math.max(0,Date.now()/1000-t);return s<60?'now':s<3600?Math.floor(s/60)+' min':s<86400?Math.floor(s/3600)+' h':Math.floor(s/86400)+' d'}
    async function act(button,path,body,after){
      if(busy)return;busy=true;button.disabled=true;
      try{const r=await call(path,body);if(after)after(r);version='';busy=false;load()}
      catch(e){busy=false;button.disabled=false;alert(e.status?e.message:'Your Mac did not answer. Check whether it arrived before you try again.');if(e.status===409){version='';load()}}}
    function request(r){
      const d=drafts[r.id]||(drafts[r.id]={values:{},note:null}),kids=[];
      const project=r.folder.split('/').filter(Boolean).pop()||r.folder;
      kids.push(el('div',{class:'top'},el('b',{textContent:project}),el('span',{class:'needs',textContent:r.agent+' needs you'})),el('div',{class:'name',textContent:r.name}),el('div',{class:'place',textContent:r.folder}));
      if(r.questions.length){for(const q of r.questions){kids.push(el('div',{class:'text',textContent:q.text}));
          const own=el('input',{value:d.values[q.id]||'',placeholder:'Your answer',ariaLabel:q.text});own.addEventListener('input',()=>{d.values[q.id]=own.value});
          for(const o of q.options){const pick=el('input',{type:'radio',name:r.id+q.id,checked:d.values[q.id]===o});pick.addEventListener('change',()=>{d.values[q.id]=o;own.value=o});kids.push(el('label',{},pick,el('span',{textContent:o})))}
          kids.push(own)}}
      else if(r.edits.length){for(const f of r.edits){const box=el('pre',{});for(const [k,t] of f.lines)box.append(el('span',{class:k==='+'?'add':k==='-'?'del':k==='~'?'gap':'',textContent:(k==='~'?'⋯':k+' '+t)+'\n'}));
          kids.push(el('div',{class:'text',textContent:f.path+'  +'+f.added+' −'+f.removed}),box)}
          kids.push(el('details',{},el('summary',{textContent:'Full request'}),el('pre',{textContent:r.details})))}
      else kids.push(el('pre',{textContent:r.details}));
      if(!r.whole)kids.push(el('p',{class:'warn',textContent:'This is too long to show in full here. Read and allow it on your Mac.'}));
      const no=el('button',{textContent:'Deny',on:()=>act(no,'/api/answer',{id:r.id,yes:false,note:d.note||''})});
      const yes=el('button',{class:'go',textContent:r.questions.length?'Send answer':r.allow,disabled:!r.whole,on:()=>Date.now()>steady&&act(yes,'/api/answer',{id:r.id,yes:true,values:d.values})});
      if(r.canNote){const note=el('textarea',{value:d.note||'',placeholder:'Tell the agent why, or what to do instead',ariaLabel:'Note to the agent',hidden:d.note===null});note.addEventListener('input',()=>{d.note=note.value});
        const more=el('button',{class:'quiet',textContent:'Deny with a note…',hidden:d.note!==null,on:()=>{d.note='';note.hidden=false;more.hidden=true;note.focus()}});kids.push(more,note)}
      kids.push(el('div',{class:'row'},no,yes));
      return el('section',{class:'card need'},kids)}
    function session(s){
      const shown=open===s.id,where=s.agent+(s.host?' on '+s.host:'');
      const mark=s.status==='Working'?el('span',{class:'working',textContent:'Working'}):s.status==='Needs you'?el('span',{class:'needs',textContent:'Needs you'}):el('span',{textContent:ago(s.time)});
      const kids=[el('button',{class:'open',ariaExpanded:String(shown),on:()=>{open=shown?'':s.id;draw()}},el('div',{class:'top'},el('span',{},el('b',{textContent:s.project}),' '+where),mark),el('div',{class:'title',textContent:s.title}))];
      if(shown){if(s.last)kids.push(el('div',{class:'text',textContent:s.last}));
        if(s.queued)kids.push(el('p',{class:'hint',textContent:s.queued+(s.queued===1?' message waits':' messages wait')+' for this turn to end.'}));
        if(s.reply){const box=el('textarea',{value:drafts[s.id]||'',placeholder:s.status==='Working'?'Send when this turn ends':'Reply',ariaLabel:'Reply'});box.addEventListener('input',()=>{drafts[s.id]=box.value});
          const send=el('button',{class:'go',textContent:s.status==='Working'?'Queue':'Send',on:()=>{if(box.value.trim())act(send,'/api/reply',{session:s.id,text:box.value},()=>{delete drafts[s.id]})}});kids.push(box,el('div',{class:'row'},send))}
        else kids.push(el('p',{class:'hint',textContent:'This session can’t take replies from Quindeo.'}))}
      return el('section',{class:'card'},kids)}
    function draw(){
      const typing=document.activeElement;
      // New activity must not close the keyboard in the middle of a sentence.
      if(typing&&typing.isConnected&&main.contains(typing)&&/^(TEXTAREA|INPUT)$/.test(typing.tagName)&&typing.type!=='radio'){
        if(!waiting){waiting=true;typing.addEventListener('blur',()=>setTimeout(()=>{waiting=false;if(state)draw()},500),{once:true})}return}
      // A request that just moved under the finger can't be allowed by that tap.
      const ids=state.requests.map(r=>r.id).join();if(ids!==shownIds){shownIds=ids;steady=Date.now()+700}
      const y=scrollY,kids=[];
      kids.push(el('h2',{textContent:state.requests.length?'Needs you':'Nothing needs you'}),state.requests.map(request));
      kids.push(el('h2',{textContent:'Sessions'}),state.sessions.length?state.sessions.map(session):el('p',{class:'hint',textContent:'No recent sessions.'}));
      kids.push(settings());main.replaceChildren(...kids.flat());scrollTo(0,y)}
    function settings(){
      const kids=[],can='serviceWorker'in navigator&&'PushManager'in window&&'Notification'in window;
      if(can){const b=el('button',{class:'quiet',textContent:state.alerts?'Turn alerts off':'Turn alerts on',on:()=>alerts(b)});kids.push(b)}
      else if(apple&&!standalone)kids.push(el('p',{class:'hint',textContent:'For alerts, tap Share, then Add to Home Screen, open Quindeo from there and pair again.'}));
      const u=el('button',{class:'quiet',textContent:'Unpair this phone',on:()=>{if(confirm('Unpair this phone?'))act(u,'/api/unpair',{})}});kids.push(u);
      return el('div',{class:'row'},kids)}
    async function alerts(button){
      button.disabled=true;
      try{const reg=await navigator.serviceWorker.register('/sw.js');await navigator.serviceWorker.ready;
        const old=await reg.pushManager.getSubscription();
        if(state.alerts){if(old)await old.unsubscribe();await call('/api/alerts',{})}
        else{if(await Notification.requestPermission()!=='granted')throw new Error('Allow notifications for Quindeo in your phone’s settings.');
          if(old)await old.unsubscribe();
          const raw=atob(state.key.replace(/-/g,'+').replace(/_/g,'/')),key=Uint8Array.from(raw,c=>c.charCodeAt(0));
          const sub=(await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:key})).toJSON();
          await call('/api/alerts',{endpoint:sub.endpoint,key:sub.keys.p256dh,auth:sub.keys.auth})}
        version='';load()}
      catch(e){alert(e.message)}
      button.disabled=false}
    load();
    """##
    static let worker = ##"""
    'use strict';
    self.addEventListener('push',e=>{let d={};try{d=e.data.json()}catch(_){}
      e.waitUntil(self.registration.showNotification(d.title||'Quindeo',{body:d.body||'An agent needs you.',tag:d.tag||'quindeo',icon:'/icon.png'}))});
    self.addEventListener('notificationclick',e=>{e.notification.close();
      e.waitUntil(self.clients.matchAll({type:'window'}).then(w=>w.length?w[0].focus():self.clients.openWindow('/')))});
    """##
}
