'use strict';
const $ = s => document.querySelector(s);
const $$ = s => Array.from(document.querySelectorAll(s));
const call = (action, params={}) => window.webkit.messageHandlers.studio.postMessage({action,...params});
const el = (tag, cls, text) => {
  const node = document.createElement(tag);
  if (cls) node.className=cls;
  if (text!==undefined) node.textContent=text;
  return node;
};
const icon = (name) => {
  const box = el('span');
  box.innerHTML = '<svg class="icon" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round">'+icons[name]+'</svg>';
  return box.firstChild;
};
$$('[data-i]').forEach(x=>x.replaceWith(icon(x.dataset.i)));
const samples = {
  travel:'清晨六点，第一班渡轮驶离了码头。\n\n风从海面吹来，带着一点咸味。沿着石板路往前走，拐过种满三角梅的院子，就能看见那座白色的灯塔。\n\n今天，我们把手机调成静音，在这座小岛上，慢慢地过一天。',
  podcast:'晚上好，欢迎收听《下班以后》。\n\n今天想和你聊聊，那些我们一直说“等有空再做”的小事。比如，去楼下新开的面包店，或者给很久没见的朋友打个电话。\n\n上一次，你把时间留给自己，是什么时候呢？',
  story:'山顶上，住着一只替星星点灯的小狐狸。\n\n每到黄昏，它就拎着一盏南瓜灯，沿着云朵搭成的梯子，一步一步爬上夜空。\n\n这天晚上，最后一颗星星悄悄对它说：“今天换我送你回家吧。”'
};
const textarea = $('#text');
let voices=[], voice, fmt='mp3', keyState={}, busy=false, gender='全部', current=null, peaks=[], currentProgress=0;
let toastTimer, waitTimer;

function toast(message, error=false) {
  const box=$('#toast');
  box.textContent=message?.message || String(message);
  box.classList.toggle('error',error);
  if (!box.matches(':popover-open')) box.showPopover();
  clearTimeout(toastTimer);
  toastTimer=setTimeout(()=>box.hidePopover(), error?7000:2600);
}
function report(err){toast(err,true)}
window.addEventListener('unhandledrejection',e=>{report(e.reason);e.preventDefault()});
function choose(parent, index){
  $$(parent+' button').forEach((btn,i)=>{
    btn.classList.toggle('chosen',i===index);
    btn.setAttribute('aria-pressed',String(i===index));
  });
}
const timestamp = s=>[Math.floor(s/60),Math.floor(s%60)].map(n=>String(n).padStart(2,'0')).join(':');
function art() {
  const svg = $('#art');
  const line = (i,t) => {
    let d='';
    for(let x=0;x<=624;x+=2){
      const u=(x-180)/440, a=Math.max(0,Math.min(1,u*1.6));
      const y=76+Math.pow(a,1.6)*(
        (35+14*t)*Math.sin(7.9*u+1.9*t+0.35)+
        (17-8*t)*Math.sin(13*u-0.9*t+1.6)+
        (t-0.5)*26
      );
      d+=(x?'L':'M')+x+' '+y.toFixed(2);
    }
    return '<path d="'+d+'" fill="none" stroke="url(#curve)" stroke-width="1.05" opacity="'+(.30+.21*Math.sin(t*3.14))+'"/>';
  };
  svg.innerHTML='<defs><linearGradient id="curve"><stop offset="30%" stop-color="#aa9eff" stop-opacity="0"/><stop offset="54%" stop-color="#8f7dff"/><stop offset="74%" stop-color="#8566f5"/><stop offset="88%" stop-color="#d57ee1"/><stop offset="100%" stop-color="#fb9f7f"/></linearGradient></defs>'+Array.from({length:43},(_,i)=>line(i,i/42)).join('');
}
art();

function confirmAction(title, desc, label) {
  const modal=$('#confirm');
  $('#confirm h2').textContent=title;
  $('#confirm p').textContent=desc;
  $('#yes').textContent=label;
  modal.returnValue='';
  modal.showModal();
  return new Promise(resolve=>modal.addEventListener('close',()=>resolve(modal.returnValue==='yes'),{once:true}));
}
$('#yes').onclick=()=>$('#confirm').close('yes');
$$('[data-close]').forEach(btn=>btn.onclick=()=>btn.closest('dialog').close(''));
$$('dialog').forEach(d=>d.addEventListener('click',e=>{
  if(e.target!==d) return;
  const {top,bottom,left,right}=d.getBoundingClientRect();
  if(e.clientX<left || e.clientX>right || e.clientY<top || e.clientY>bottom) d.close('');
}));
function updateKey(state) {
  keyState=state;
  $('.dot').classList.toggle('set',!!state.configured);
  $('#settings').title=state.configured?'已配置专属 API Key，未验证可用性':'尚未配置专属 API Key';
}
window.openSettings=function(){
  if ($('dialog[open]') || busy) return;
  $('#secret').value='';
  $('#secret').type='password';
  $('#reveal').replaceChildren(icon('eye'));
  $('#secret').placeholder=keyState.configured?'已设置，留空保留现有密钥':'粘贴 Agent Plan 专属 API Key';
  $('#remember').checked=!!keyState.remembered;
  $('#forget').hidden=!keyState.configured;
  $('#api').showModal();
  $('#secret').focus();
};
$('#settings').onclick=window.openSettings;
$('#getKey').onclick=()=>call('plan');
$('#docs').onclick=()=>call('help');
$('#api').onclose=()=>$('#secret').value='';
$('#reveal').onclick=()=>{
  const visible=$('#secret').type==='password';
  $('#secret').type=visible?'text':'password';
  $('#reveal').replaceChildren(icon(visible?'eye-off':'eye'));
  $('#reveal').title=visible?'隐藏密钥':'显示密钥';
  $('#reveal').setAttribute('aria-label',$('#reveal').title);
};
$('#save').onclick=async()=>{
  const key=$('#secret').value.trim(), remember=$('#remember').checked;
  if(!key && !keyState.configured){$('#secret').focus();return report('请先填写 Agent Plan 专属 API Key。')}
  $('#save').disabled=true;
  try {
    updateKey(await call('setKey',{key,remember}));
    $('#api').close();
    toast(remember?'已保存到这台 Mac 的钥匙串。':'已设置密钥，仅本次运行有效。');
  } finally {$('#save').disabled=false}
};
$('#forget').onclick=async()=>{
  if(!await confirmAction('移除密钥？','只移除此应用在本机保留的密钥。方舟控制台中的密钥不受影响。','移除'))return;
  updateKey(await call('forget'));
  $('#api').close();
  toast('已移除本机密钥。');
};
function updateText(){
  const raw=textarea.value;
  const n=Array.from(raw).length;
  $('#count').textContent=n.toLocaleString('en-US')+' / 3,000 字';
  $('#count').classList.toggle('danger',n>3000);
  $('#examples').hidden=n>0;
  $('#clear').disabled=busy || !n;
  const en=raw.match(/[A-Za-z]+(['-][A-Za-z]+)*/g)||[];
  const rest=raw.replace(/[a-zA-Z\s\p{P}]/gu,'');
  const estimate=Math.ceil((Array.from(rest).length/4.5+en.length/2.5+(raw.match(/[，。：！？,.;!?]/g)||[]).length*.16)/(1+$('#rate').value/100));
  $('#eta').textContent='预计时长 '+timestamp(estimate);
}
textarea.oninput=updateText;
function setText(text){
  textarea.value=text;
  updateText();
  textarea.scrollTop=0;
}
$$('[data-sample]').forEach(btn=>btn.onclick=()=>{
  setText(samples[btn.dataset.sample]);
  textarea.focus();textarea.setSelectionRange(0,0);
});
$('#clear').onclick=async()=>{
  if(await confirmAction('清空文稿？','已生成的音频和历史记录会保留。','清空')){
    setText('');textarea.focus();
  }
};
async function canReplace(text) {
  return !textarea.value.trim() || textarea.value===text || await confirmAction('替换当前文稿？','编辑区里的文字将被替换，未生成的内容不会保留。','替换');
}
$('#import').onclick=async()=>{
  const text=await call('import');
  if(text && await canReplace(text)){
    setText(text);
    if(Array.from(text).length>3000) report('已导入全文，每次最多生成 3,000 字，请分段编辑。');
  }
};
function portrait(img,v) {
  const n=voices.filter(item=>item.gender===v.gender).indexOf(v)%6;
  img.src=(v.gender==='女声'?'voice':'male')+(n||'')+'.svg';
  img.alt='';
}
function showVoice(v) {
  voice=v;
  portrait($('#speaker img'),v);
  $('#speaker strong').textContent=v.name;
  $('#speaker small').textContent=v.gender+' · '+v.kind;
}
function renderVoices() {
  const term=$('#filter').value.trim().toLowerCase();
  const list=$('#list');
  const items=voices.filter(v=>(gender==='全部' || v.gender===gender) && [v.name,v.gender,v.kind,v.id].join(' ').toLowerCase().includes(term));
  $('#num').textContent=items.length+' 个';
  list.replaceChildren();
  items.forEach(v=>{
    const btn=el('button',v===voice?'chosen':'');
    const img=el('img','face');
    portrait(img,v);
    const name=el('span','voiceName');
    name.append(el('strong','',v.name),el('small','',v.gender+' · '+v.kind));
    btn.append(img,name);
    btn.title=v.id;
    btn.setAttribute('aria-pressed',String(v===voice));
    if(v===voice)btn.append(icon('check'));
    btn.onclick=()=>{showVoice(v);$('#picker').close()};
    list.append(btn);
  });
  if(!items.length) list.append(el('div','empty','没有找到匹配的音色'));
  list.scrollTop=0;
}
$('#filter').oninput=renderVoices;
$$('#gender button').forEach((b,i)=>b.onclick=()=>{
  gender=b.textContent;
  choose('#gender',i);renderVoices();
});
$('#speaker').onclick=()=>{
  $('#filter').value='';gender='全部';choose('#gender',0);
  renderVoices();$('#picker').showModal();
  $('#filter').focus();
};
const styleInput=$('#styleInput');
function showCount() { $('#styleCount').textContent=styleInput.value.length+' / 160' }
function selectStyle(value){
  styleInput.value=value;
  styleInput.scrollTop=0;
  showCount();
}
styleInput.addEventListener('input',showCount);
function slide(s) {
  const value=Number(s.value);
  s.style.setProperty('--progress',(value+50)/1.5+'%');
  const label=s.id==='rate'?(1+value/100).toFixed(2)+'×':(100+value)+'%';
  s.parentElement.querySelector('output').textContent=label;
  s.setAttribute('aria-valuetext',label);
  updateText();
}
$$('.slider input').forEach(s=>{
  s.oninput=()=>slide(s);
  s.ondblclick=()=>{s.value=0;slide(s)};
});
function selectFormat(value) {fmt=value;choose('#format',value==='mp3'?0:1)}
$$('#format button').forEach(b=>b.onclick=()=>selectFormat(b.textContent.toLowerCase()));
function apply(script={}) {
  showVoice(voices.find(v=>v.id===script.speaker)||voices[0]);
  selectStyle(script.style||'');
  selectFormat(script.format||'mp3');
  for(const s of $$('.slider input')) {s.value=script[s.id]||0;slide(s)}
  $('#subs').checked=!!script.subtitle;
}
$('#reset').onclick=()=>{apply();toast('已恢复默认配音设置。')};
function getScript(){
  return {text:textarea.value.trim(),speaker:voice.id,rate:+$('#rate').value,volume:+$('#volume').value,
          format:fmt,style:styleInput.value.trim(),subtitle:$('#subs').checked};
}
function lock(yes){
  busy=yes;
  textarea.readOnly=yes;
  styleInput.readOnly=yes;
  $$('.controls button:not(#generate),.controls input,#import,#clear,#settings,#history').forEach(e=>e.disabled=yes);
  $('#generate span').textContent=yes?'停止生成':'生成配音';
  $('#generate svg').replaceWith(icon(yes?'square':'audio-lines'));
  $('kbd').hidden=yes;
  $('#idle').hidden=!yes && !!current;
  $('#track').hidden=yes || !current;
  $('#art').style.display=!yes && !!current?'none':'block';
  if(yes) $('#toast').hidePopover();
  $('#disc').replaceChildren(icon(yes?'loader-circle':'headphones'));
  $('#disc svg').classList.toggle('spin',yes);
  $('#idle h3').textContent=yes?'豆包正在配音':'音频预览';
  $('#idle p').textContent=yes?'正在连接语音服务…':'生成后可在这里试听和导出';
  $('#usage').textContent=yes?'中途停止也可能消耗额度':'生成将消耗 Agent Plan 额度';
  clearInterval(waitTimer);
  if(yes) {
    const start=Date.now();
    waitTimer=setInterval(()=>$('#idle p').textContent='已等待 '+Math.floor((Date.now()-start)/1000)+' 秒',1000);
  }
  updateText();
}
async function generate(){
  if(busy){await call('stop');return}
  if(!textarea.value.trim()){textarea.focus();return toast('请先输入文稿，或选择一段示例。')}
  if(Array.from(textarea.value).length>3000){return report('单次最多 3,000 字，请分段生成。')}
  if(!keyState.configured){window.openSettings();return}
  lock(true);
  try{
    const result=await call('generate',{script:getScript()});
    showTrack(result);
    if(!result.saved)report('历史记录写入失败，请在退出或再次生成前导出音频。');
    else if(result.item.script.subtitle && !result.item.hasSrt) report('配音已完成。服务未返回有效时间戳，本次没有字幕。');
  }catch(err){report(err)}
  finally{lock(false)}
}
$('#generate').onclick=generate;
document.addEventListener('keydown',e=>{
  if($('dialog[open]') || busy || e.isComposing)return;
  if(e.key==='Enter' && (e.metaKey||e.ctrlKey)){e.preventDefault();generate()}
  if(e.code==='Space' && current && document.activeElement===document.body){e.preventDefault();call('play')}
});
function draw(){
  if(!current) return;
  const canvas=$('#wave'), g=canvas.getContext('2d');
  const w=canvas.width,h=canvas.height,n=Math.max(12,Math.floor(canvas.clientWidth/4.5));
  g.clearRect(0,0,w,h);
  const stride=w/n;
  g.lineCap='round';
  g.lineWidth=stride*.58;
  for(let j=0;j<n;j++){
    const slice=peaks.slice(Math.floor(j*peaks.length/n),Math.ceil((j+1)*peaks.length/n));
    const level=Math.max(.06,...slice)*h*.41;
    g.strokeStyle=(j+.5)/n<currentProgress?'#674ee7':'#bcb2ed';
    g.beginPath();
    g.moveTo((j+.5)*stride,h/2-level);
    g.lineTo((j+.5)*stride,h/2+level);
    g.stroke();
  }
}
window.tick=(seconds,playing)=>{
  if(!current)return;
  currentProgress=seconds/current.seconds;
  $('#seek').value=Math.round(currentProgress*1000);
  $('#elapsed').textContent=timestamp(seconds)+' / '+timestamp(current.seconds);
  const btn=$('#play');
  const title=playing?'暂停':'播放';
  if(btn.title!==title){
    btn.title=title;btn.setAttribute('aria-label',title);
    btn.replaceChildren(icon(playing?'pause':'play'));
  }
  draw();
};
new ResizeObserver(draw).observe($('#wave'));
function showTrack(result){
  current=result.item;
  peaks=result.peaks;
  const v=voices.find(v=>v.id===current.script.speaker);
  $('#trackTitle').textContent=(v?.name||'配音')+'  ·  '+current.script.format.toUpperCase();
  $('#srt').hidden=!current.hasSrt;
  $('#export span').textContent='导出音频';
  window.tick(0,false);
  requestAnimationFrame(draw);
}
$('#play').onclick=()=>call('play');
$('#seek').oninput=e=>call('seek',{position:Number(e.target.value)/1000});
async function saveAs(srt) {
  if(await call('export',{srt})) toast(srt?'字幕已导出。':'音频已导出。');
}
$('#srt').onclick=()=>saveAs(true);
$('#export').onclick=()=>saveAs(false);
async function fillHistory(){
  const items=await call('history');
  const box=$('#records');
  box.replaceChildren();
  if(!items.length){box.append(el('div','empty','还没有配音记录'));return}
  for(const item of items){
    const row=el('div','row record'),load=el('button'),remove=el('button','small'),img=el('img','face'),info=el('span','voiceName');
    const v=voices.find(v=>v.id===item.script.speaker)||voices[0];
    portrait(img,v);
    const date=new Date(item.date*1000).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit',hour12:false});
    info.append(el('strong','',item.script.text.replace(/\s+/g,' ')),el('small','',[v.name,item.script.format.toUpperCase(),timestamp(item.seconds),date].join('  ·  ')));
    load.append(img,info);
    load.onclick=async()=>{
      if(!await canReplace(item.script.text))return;
      const selected=await call('select',{id:item.id});
      setText(item.script.text);apply(item.script);showTrack(selected);lock(false);
      $('#recent').close();
    };
    remove.title='移到废纸篓';
    remove.setAttribute('aria-label',remove.title);
    remove.append(icon('trash-2'));
    remove.onclick=async()=>{
      if(!await confirmAction('移到废纸篓？','此记录的文稿和配音文件将移到废纸篓。已导出的文件不受影响。','移到废纸篓'))return;
      await call('delete',{id:item.id});
      if(current?.id===item.id){current=null;peaks=[];lock(false)}
      await fillHistory();
    };
    row.append(load,remove);
    box.append(row);
  }
}
$('#history').onclick=async()=>{await fillHistory();$('#recent').showModal()};
async function boot(){
  const data=await call('init');
  voices=data.voices;
  if(!voices?.length)throw Error('音色库加载失败，请重新打开声笺。');
  updateKey(data.state);
  apply(data.last.script);
  lock(false);
  if(data.warning) report(data.warning);
  document.body.dataset.ready='yes';
}
boot();

function renderPresets(items) {
  const box=$('#presetList');
  box.replaceChildren();
  for (const p of items) {
    const v=voices.find(x=>x.id===p.speaker);
    if(!v)continue;
    const row=el('div','row record'),btn=el('button'),img=el('img','face'),info=el('span','voiceName');
    portrait(img,v);
    const detail=[v.name,(1+p.rate/100).toFixed(2)+'×','音量 '+(100+p.volume)+'%'].join('  ·  ');
    info.append(el('strong','',p.name),el('small','',detail),el('small','',p.style||'自然'));
    btn.append(img,info);
    btn.onclick=()=>{
      apply({...p,subtitle:$('#subs').checked,format:fmt});
      $('#presets').close();toast('已应用「'+p.name+'」');
    };
    row.append(btn);
    if(!p.builtin) {
      const del=el('button','small');
      del.title='删除预设';
      del.setAttribute('aria-label',del.title);
      del.append(icon('trash-2'));
      del.onclick=async()=>{
        if(await confirmAction('删除预设「'+p.name+'」？','历史配音会完整保留。','删除')) {
          renderPresets(await call('removePreset',{name:p.name}));
        }
      };
      row.append(del);
    }
    box.append(row);
  }
}
$('#presetBtn').onclick=async()=>{
  const items=await call('presets');
  renderPresets(items);
  $('#presetName').value='';
  $('#presets').showModal();$('#presetList').scrollTop=0;
};
$('#savePreset').onclick=async()=>{
  const name=$('#presetName').value.trim();
  if(!name){$('#presetName').focus();return report('请先给预设起个名字。')}
  const {speaker,rate,volume,style}=getScript();
  renderPresets(await call('savePreset',{name,speaker,rate,volume,style}));
  $('#presetName').value='';
  $('#presetList').scrollTop=0;
  toast('已保存「'+name+'」，可用 peiyin --preset 指定。');
};
$('#presetName').addEventListener('keydown',e=>{
  if(e.key==='Enter' && !e.isComposing)$('#savePreset').click();
});
