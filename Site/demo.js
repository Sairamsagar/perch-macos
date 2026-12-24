const $=q=>document.querySelector(q);
const buttons=[...document.querySelectorAll('.modes button')], box=$('.demo');
let current=0;
function view(index,agent,status,content){
  current=index;
  buttons.forEach((b,i)=>b.setAttribute('aria-pressed',i===index));
  $('#agent').textContent=agent;
  $('#agent-logo').src='marks/'+(agent==='Quindeo'?'Quindeo':agent==='Claude Code'?'claude':'codex')+'.svg';
  $('#status').textContent='● '+status;
  $('#status').style.color=status==='Needs you'?'#ffd18e':'#8ce9c7';
  box.innerHTML=content;
}
function show(index){
  if(index===0){
    view(0,'Claude Code','Needs you','<strong>Run this command?</strong><code><span>$</span> pnpm run build</code><div class="line"><small>~/Projects/orchard</small><button>Deny</button><button>Allow once</button></div>');
    $('.line button').onclick=()=>result(false);
    $('.line button:last-child').onclick=()=>result(true);
  }
  if(index===1)reply('Codex','Fieldnotes','The offline sync changes are ready. All 24 tests passed.');
  if(index===2){
    view(2,'Quindeo','3 sessions',['Orchard · Claude Code','Fieldnotes · Codex','Tide · Codex'].map((name,i)=>'<button class="row">'+name+'<small>'+['Needs you','Finished','Finished'][i]+' ›</small></button>').join(''));
    const rows=document.querySelectorAll('.row');
    rows[0].onclick=()=>show(0);
    rows[1].onclick=()=>show(1);
    rows[2].onclick=()=>reply('Codex','Tide','Reviewed the layout and updated the snapshot tests.');
  }
  if(index===3)view(3,'Codex','Usage','<strong>Plan limits</strong><div class="row">5 hours<small>28% used</small></div><div class="meter"><i style="width:28%"></i></div><div class="row">Weekly<small>64% used</small></div><div class="meter"><i style="width:64%"></i></div>');
}
function result(yes){
  view(0,'Claude Code',yes?'Finished':'Declined','<strong>'+(yes?'Build complete':'Command denied')+'</strong><p>'+(yes?'Orchard built in 2.4s with no errors.':'Claude skipped the build and is waiting for your next step.')+'</p><div class="line"><button>Try again</button><button>Reply →</button></div>');
  $('.line button').onclick=()=>show(0);
  $('.line button:last-child').onclick=()=>reply('Claude Code','Orchard',yes?'Build passed. What would you like to do next?':'I skipped the build. What should I check instead?');
}
function reply(agent,name,text){
  view(1,agent,'Finished','<strong>'+name+'</strong><p>'+text+'</p><form class="chat"><input required maxlength="90" placeholder="Type a follow-up…" aria-label="Demo follow-up"><button>Send ↑</button></form>');
  $('.chat').onsubmit=e=>{
    e.preventDefault();
    const value=$('.chat input').value.trim();
    if(!value)return;
    view(1,agent,'Demo','<strong>Reply preview</strong><code></code><div class="line"><button>Another reply</button></div>');
    $('.demo code').textContent=value;
    $('.line button').onclick=()=>reply(agent,name,text);
  }
}
buttons.forEach((b,i)=>b.onclick=()=>show(i));
$('#reset').onclick=()=>show(0);
show(0);
const colors=[['Mint','#7be2bc','#3aaf90'],['Lilac','#b8acff','#7862ca'],['Coral','#ff988a','#e46755']];
colors.forEach(([name,body,wing],i)=>{
  const button=document.createElement('button');
  button.setAttribute('aria-label',name);
  button.setAttribute('aria-pressed',i===0);
  button.innerHTML='<svg viewBox="0 0 17 15"><use href="#pet"/></svg>';
  button.style.cssText='--body:'+body+';--wing:'+wing;
  button.onclick=()=>{
    document.documentElement.style.cssText=button.style.cssText;
    document.querySelectorAll('.chooser button').forEach(b=>b.setAttribute('aria-pressed',b===button));
  };
  $('.chooser').append(button);
});
const providers=[
  ['Codex','codex','App server · Optional terminal hooks'],
  ['Claude Code','claude','Streaming JSON · Optional terminal hooks'],
  ['Grok Build','grok','Agent Client Protocol · Optional terminal hooks'],
  ['Copilot CLI','copilot'],['opencode','opencode'],
  ['Gemini CLI','gemini','Agent Client Protocol · Optional terminal hooks'],
  ['Kilo Code','kilo'],['Qwen Code','qwen'],['Kiro','kiro-cli','Agent Client Protocol · New chats only'],
  ['Antigravity','agy'],['Factory Droid','droid'],['Devin','devin'],['Amp','amp','Streaming JSON · Text only']
];
providers.forEach(([name,file,transport],index)=>{
  const btn=document.createElement('button');
  btn.setAttribute('aria-pressed',String(index===0));
  btn.setAttribute('aria-label',name);btn.title=name;
  const icon=document.createElement('img');icon.alt='';icon.src='marks/'+file+'.svg';
  btn.append(icon);
  btn.onclick=()=>{
    document.querySelectorAll('.marks button').forEach(b=>b.setAttribute('aria-pressed',String(b===btn)));
    $('#provider-name').textContent=name;
    $('#transport').textContent=transport||'Agent Client Protocol';
  };
  $('.marks').append(btn);
});
$('.marks button').click();
// Picture names come from this list, never from the page's own text.
const views=['Next','Providers','Sessions','Usage','Chat','Compact','Peek'];
let selectedView='Providers', laptop=14;
for(const group of ['views','sizes']){
  const controls=Array.from(document.querySelectorAll('.'+group+' button'));
  for(const control of controls){
    control.onclick=()=>{
      controls.forEach(b=>b.setAttribute('aria-pressed',String(control===b)));
      if(group==='views')selectedView=views.find(v=>v===control.textContent)||'Next';
      else laptop=control.textContent.startsWith('16')?16:14;
      $('#shot').src='preview/'+laptop+'-'+selectedView+'.png';
      $('#shot').alt='Quindeo '+selectedView+' preview on a '+laptop+'-inch MacBook Pro';
      $('.screen').classList.toggle('large',laptop===16);
      $('.screen').classList.toggle('compact',selectedView==='Compact');
      $('.screen').classList.toggle('peek',selectedView==='Peek');
    };
  }
}
