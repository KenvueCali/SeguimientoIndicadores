/* La pregunta del millón · KINGO */
(function(){
 const $=id=>document.getElementById(id), esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const ctx=()=>window.getSalaJuegosContext?.()||null, rpc=(n,a)=>window.rpc(n,a);
  async function rpcWithTimeout(n,a,ms=12000){let id;try{return await Promise.race([rpc(n,a),new Promise((_,reject)=>{id=setTimeout(()=>reject(new Error('El servicio '+n+' tardó más de '+Math.round(ms/1000)+' segundos.')),ms);})]);}finally{clearTimeout(id);}}
 const iso=v=>v?new Date(v).toISOString():null, local=v=>{if(!v)return '';const d=new Date(v),z=n=>String(n).padStart(2,'0');return d.getFullYear()+'-'+z(d.getMonth()+1)+'-'+z(d.getDate())+'T'+z(d.getHours())+':'+z(d.getMinutes());};
 let challenges=[],activeId=null,timer=null,channel=null,lastWinner=null,shareData=null;const openedClues=new Set();
 function addClue(text='',at=''){
  const host=$('million-clues');if(!host)return;
  const row=document.createElement('div');row.dataset.clue='1';row.className='card';row.style.padding='10px';
  row.innerHTML='<div class="row"><b></b><button type="button" class="sec">Quitar</button></div><label>Texto de la pista</label><textarea rows="2" maxlength="500" placeholder="Redacta una pista">'+esc(text)+'</textarea><label>Fecha y hora de publicación</label><input type="datetime-local" value="'+esc(local(at))+'">';
  row.querySelector('b').textContent='Pista '+(host.children.length+1);
  row.querySelector('button').onclick=()=>{row.remove();[...host.children].forEach((x,i)=>x.querySelector('b').textContent='Pista '+(i+1));};host.appendChild(row);
 }
 function form(a={}){
  return '<div class="card" id="million-editor"><div class="row"><div><span class="tag">DESAFÍO ESPECIAL</span><h3 style="margin:6px 0">Crear / editar acertijo</h3><p class="mute">El administrador redacta el enunciado, la respuesta y las pistas.</p></div><button type="button" class="sec" onclick="kingoMillionClear()">Limpiar</button></div>'+
  '<input id="million-id" type="hidden" value="'+esc(a.id||'')+'"><label>Nombre del desafío</label><input id="million-title" maxlength="100" value="'+esc(a.title||'')+'" placeholder="Ej. La pregunta del millón de diciembre">'+
  '<label>Acertijo / pregunta visible</label><textarea id="million-question" rows="4" maxlength="1200" placeholder="Escribe el acertijo">'+esc(a.question||'')+'</textarea>'+
  '<div class="row"><div style="flex:1;min-width:220px"><label>Respuesta correcta (privada)</label><input id="million-answer" maxlength="200" value="" placeholder="'+(a.id?'Escribe aquí la nueva respuesta para reemplazar la actual':'Solo visible para el administrador')+'"><small class="mute">'+(a.id?'Si la dejas vacía, se conserva la respuesta actual. Puedes cambiarla aunque ya existan participantes.':'Esta respuesta solo la ve el administrador.')+'</small></div><div style="flex:1;min-width:220px"><label>Otras respuestas aceptadas (separadas por |)</label><input id="million-accepted" value="'+esc((a.accepted||[]).join(' | '))+'" placeholder="Variante 1 | Variante 2"></div></div>'+
  '<div class="row"><div style="flex:1;min-width:140px"><label>Premio en puntos</label><input id="million-points" type="number" min="0" max="1000000" value="'+Number(a.points||0)+'"></div><div style="flex:1;min-width:180px"><label>Inicio</label><input id="million-start" type="datetime-local" value="'+local(a.starts_at||new Date(Date.now()+3600000))+'"></div><div style="flex:1;min-width:180px"><label>Fin</label><input id="million-end" type="datetime-local" value="'+local(a.ends_at||new Date(Date.now()+86400000))+'"></div></div>'+
  '<div class="row"><b>Pistas programadas</b><button type="button" class="sec" onclick="kingoMillionAddClue()">＋ Agregar pista</button></div><div id="million-clues"></div>'+
  '<div class="row"><label>Estado</label><select id="million-status"><option value="borrador">Borrador</option><option value="programado">Programado</option><option value="cancelado">Cancelado</option></select><button type="button" id="million-save" onclick="kingoMillionSave()">Guardar acertijo</button></div><p id="million-save-status" class="mute" aria-live="polite">Las pistas se publican automáticamente a la hora programada.</p></div>';
 }
 function adminHtml(){return '<div id="million-admin"><div class="card" style="background:linear-gradient(120deg,#172f59,#6650a0);color:white;border:0"><span>DESAFÍO ESPECIAL · KINGO</span><h2 style="color:white;margin:5px 0">LA PREGUNTA DEL MILLÓN</h2><p style="margin:0;color:#eee7ff">Tú redactas el acertijo, la respuesta y cada pista. KINGO gestiona la publicación y el ganador.</p></div>'+form()+'<div class="card"><h3>Historial de desafíos</h3><div id="million-list" class="mute">Cargando…</div></div></div>';}
 async function adminLoad(){
  const c=ctx();if(!c?.S?.a)return;
  const data=await rpcWithTimeout('kingo_acertijo_admin_estado',{p_admin:c.S.clave});challenges=data?.challenges||[];
  const host=$('million-list');if(!host)return;
  host.innerHTML=challenges.length?challenges.map(a=>'<div style="padding:12px 0;border-bottom:1px solid var(--line)"><div class="row"><b>'+esc(a.title)+'</b><span class="tag">'+esc(a.status)+'</span></div><p class="mute">'+esc(a.question)+'</p><div class="row"><span class="mute">'+Number(a.points)+' pts · '+(a.clues||[]).length+' pistas · '+(a.attempts||[]).length+' participantes</span><span>'+(a.winner_name?'🏆 '+esc(a.winner_name):'Sin ganador')+'</span><button type="button" class="sec" data-id="'+esc(a.id)+'" onclick="kingoMillionEdit(this.dataset.id)">Editar</button></div></div>').join(''):'Aún no hay acertijos creados.';
 }
 async function save(){
  const c=ctx(),status=$('million-save-status'),say=t=>{if(status)status.textContent=t;};
  if(!c?.S?.a)return;
  const title=$('million-title').value.trim(),question=$('million-question').value.trim(),answer=$('million-answer').value.trim(),points=Number($('million-points').value),start=$('million-start').value,end=$('million-end').value;
  const rows=[...document.querySelectorAll('#million-clues [data-clue]')],clues=rows.map((r,i)=>({order:i+1,text:r.querySelector('textarea').value.trim(),publish_at:iso(r.querySelector('input').value)}));
  const editing=!!$('million-id').value;
   if(!title||!question||(!editing&&!answer)||!start||!end){say('Completa el nombre, acertijo, '+(editing?'':'respuesta y ' )+'vigencia.');return;}
  if(new Date(end)<=new Date(start)){say('La fecha final debe ser posterior al inicio.');return;}
  if(!Number.isInteger(points)||points<0||points>1000000){say('El premio debe estar entre 0 y 1.000.000 puntos.');return;}
  if(rows.length>20||clues.some(x=>!x.text||!x.publish_at)){say('Completa todas las pistas y sus horarios. Máximo 20.');return;}
  const btn=$('million-save');btn.disabled=true;btn.textContent='Guardando…';
  try{
   await rpc('kingo_acertijo_admin_guardar',{p_admin:c.S.clave,p_id:$('million-id').value||null,p_titulo:title,p_pregunta:question,p_respuesta:answer,p_aceptadas:$('million-accepted').value.split('|').map(x=>x.trim()).filter(Boolean),p_puntos:points,p_inicio:iso(start),p_fin:iso(end),p_pistas:clues,p_estado:$('million-status').value});
   say('Guardado. Las pistas se mostrarán automáticamente según su horario.');await adminLoad();const e=$('million-editor');if(e)e.outerHTML=form();
  }catch(e){say('No se pudo guardar: '+(e.message||'Error'));}
  finally{if(btn){btn.disabled=false;btn.textContent='Guardar acertijo';}}
 }
 function edit(id){const a=challenges.find(x=>x.id===id);if(!a)return;const e=$('million-editor');if(e)e.outerHTML=form({...a,answer:''});$('million-status').value=['borrador','cancelado'].includes(a.status)?a.status:'programado';(a.clues||[]).forEach(p=>addClue(p.text,p.publish_at));const editor=$('million-editor');if(editor)editor.scrollIntoView({behavior:'smooth',block:'start'});}
 function clear(){const e=$('million-editor');if(e)e.outerHTML=form();}
 function userHtml(){return '<section id="million-user" class="card"><p class="mute">Cargando La pregunta del millón…</p></section>';}
 function revealClue(btn){const card=btn?.closest('.million-clue');if(!card)return;const idx=[...card.parentElement.querySelectorAll('.million-clue')].indexOf(card);const clue=(window.__millionCurrentClues||[])[idx];const key=String(clue?.id||clue?.order||idx);const open=!card.classList.contains('open');card.classList.toggle('open',open);btn.setAttribute('aria-expanded',String(open));const label=btn.querySelector('small:last-child');if(label)label.textContent=open?'Pista abierta':'✨ Toca para abrir el sobre';if(open)openedClues.add(key);else openedClues.delete(key);}
 function protectClueText(){if(window.__millionCopyGuard)return;window.__millionCopyGuard=true;const inside=e=>e.target?.closest?.('#million-user');const editable=e=>e.target?.closest?.('input,textarea,[contenteditable="true"]');['copy','cut','contextmenu','selectstart','dragstart'].forEach(type=>document.addEventListener(type,e=>{if(inside(e)&&!editable(e)){e.preventDefault();if(type==='copy')window.kingoNotify?.('Pistas protegidas','Piensa y resuelve el desafío sin copiar el texto.','info');}},true));document.addEventListener('keydown',e=>{if(inside(e)&&!editable(e)&&(e.ctrlKey||e.metaKey)&&['c','x','a','s','u','p'].includes(e.key.toLowerCase())){e.preventDefault();}},true);}
 function recentBanner(w,currentId=null){if(!w?.name||String(w.id)===String(currentId))return '';const own=String(w.cedula)===String(ctx()?.S?.ced);return '<div class="card" style="text-align:center;margin-top:12px"><b>🏆 Ganador reciente de La pregunta del millón</b><p style="margin:5px 0"><b>'+esc(w.name)+'</b> · '+Number(w.points||0)+' puntos</p>'+(own?'<button type="button" onclick="kingoMillionShare()">Compartir mi logro</button>':'')+'</div>';}
 function render(s){
  if(!s||(!s.available&&!s.scheduled&&!s.winner_name&&!s.finished))return '<section id="million-user" class="card"><span class="tag">KINGO · DESAFÍO ESPECIAL</span><h2 style="margin:7px 0">LA PREGUNTA DEL MILLÓN</h2><p class="mute">Pronto habrá un nuevo acertijo. Mantente atento a la Sala de juegos.</p>'+recentBanner(s?.recent_winner)+'</section>';
  const c=ctx(),isWinner=!!s.winner_cedula&&String(s.winner_cedula)===String(c?.S?.ced),closed=!!s.winner_name||!!s.finished,clues=s.clues||[];
  return '<section id="million-user" class="card" style="border:1px solid rgba(101,84,164,.35);background:linear-gradient(145deg,rgba(101,84,164,.07),var(--card))"><div class="row"><span class="tag">DESAFÍO ESPECIAL · KINGO</span><span class="live-pill">'+(closed?'DESAFÍO CERRADO':s.scheduled?'PRÓXIMAMENTE':'EN JUEGO')+'</span></div><h2 style="font-size:1.65rem;margin:9px 0 3px">LA PREGUNTA DEL MILLÓN</h2><h3>'+esc(s.title||'')+'</h3><p>'+esc(s.question||'')+'</p><div class="row"><span class="tag">🏆 Premio: '+Number(s.points||0)+' puntos</span><span class="mute">Finaliza '+new Date(s.ends_at).toLocaleString('es-CO')+'</span></div>'+
  (s.scheduled?'<p class="mute">El desafío comenzará automáticamente a la hora indicada.</p>':'')+
  '<style>@keyframes millionGlow{0%,100%{box-shadow:0 0 10px rgba(245,190,65,.28),0 0 0 1px rgba(245,190,65,.2)}50%{box-shadow:0 0 22px rgba(245,190,65,.62),0 0 0 1px rgba(245,190,65,.55)}}@keyframes millionFlap{0%{transform:rotateX(0)}100%{transform:rotateX(180deg)}}.million-clue{position:relative;overflow:hidden;border:1px solid rgba(245,190,65,.62);border-radius:14px;background:linear-gradient(135deg,rgba(255,248,222,.98),rgba(255,255,255,.96));color:#243b58;padding:14px;margin:10px 0;animation:millionGlow 2.4s ease-in-out infinite}.million-clue button{width:100%;display:flex;align-items:center;gap:13px;text-align:left;background:transparent;color:#243b58;padding:2px}.million-envelope{width:54px;height:40px;flex:none;position:relative;border-radius:5px;background:linear-gradient(145deg,#f7d77b,#e8ad38);box-shadow:0 3px 8px #9c762b55;clip-path:polygon(0 0,100% 0,100% 100%,0 100%)}.million-envelope:before{content:"";position:absolute;inset:0;background:linear-gradient(145deg,transparent 49%,#d99c28 50%,#f5cb67 100%);clip-path:polygon(0 0,50% 58%,100% 0,100% 100%,0 100%)}.million-envelope:after{content:"";position:absolute;left:0;right:0;top:0;height:60%;background:#ffdf8c;clip-path:polygon(0 0,100% 0,50% 100%);transform-origin:top;transition:transform .55s ease;z-index:2}.million-clue.open .million-envelope:after{transform:rotateX(180deg)}.million-clue.open{animation:none;background:linear-gradient(135deg,#fff9e9,#fff);border-color:#d5a43b}.million-clue .million-clue-copy{display:none;padding:12px 4px 2px;border-top:1px dashed #d8b65e;margin-top:10px;line-height:1.65;white-space:pre-wrap}.million-clue.open .million-clue-copy{display:block;animation:millionAppear .45s ease both}@keyframes millionAppear{from{opacity:0;transform:translateY(8px)}to{opacity:1;transform:translateY(0)}}.million-clue button:focus-visible{outline:3px solid #087f8c;outline-offset:3px;border-radius:8px}</style><div class="card" style="margin:12px 0"><div class="row"><b>💡 Pistas secretas</b><span class="tag">Abre cada sobre</span></div>'+(s.next_clue?'<div class="card" style="margin:10px 0;padding:12px;border:1px solid rgba(101,84,164,.28);background:rgba(101,84,164,.06)"><b>⏳ Próxima pista: Sobre '+Number(s.next_clue.order||0)+'</b><p class="mute" style="margin:5px 0 0">Se habilitará el '+esc(new Date(s.next_clue.publish_at).toLocaleString('es-CO',{dateStyle:'full',timeStyle:'short'}))+'.</p></div>':'')+(clues.length?clues.map((x,i)=>{const opened=openedClues.has(String(x.id||x.order||i));const when=x.publish_at||x.published_at||x.created_at;const stamp=when?new Date(when).toLocaleString('es-CO',{dateStyle:'medium',timeStyle:'short'}):'Publicada';return '<article class="million-clue '+(opened?'open':'')+'"><button type="button" aria-expanded="'+opened+'" onclick="kingoMillionRevealClue(this)"><span class="million-envelope" aria-hidden="true"></span><span style="flex:1"><b>Sobre '+(i+1)+' · Pista desbloqueada</b><small style="display:block;color:#735d32;margin-top:3px">📅 '+esc(stamp)+'</small><small style="display:block;color:#8b6a24;font-weight:800;margin-top:3px">'+(opened?'Pista abierta':'✨ Toca para abrir el sobre')+'</small></span><span aria-hidden="true" style="font-size:1.4rem">✉️</span></button><div class="million-clue-copy">'+esc(x.text)+'</div></article>';}).join(''):'<p class="mute">Las pistas aparecerán automáticamente según el horario. ¡Mantente atento!</p>')+'</div>'+
  (s.winner_name?'<div class="card" style="text-align:center"><div style="font-size:2rem">🏆</div><h3>¡Tenemos ganador!</h3><b>'+esc(s.winner_name)+'</b><p class="mute">Ha resuelto el acertijo y ganó '+Number(s.points||0)+' puntos KINGO.</p>'+(isWinner?'<button type="button" onclick="kingoMillionShare()">Compartir logro</button>':'')+'</div>':
  s.finished?'<p class="mute">El tiempo terminó. El desafío se cerró sin ganador.</p>':
  s.scheduled?'':'<div><div class="row"><b>Tus oportunidades</b><b id="million-attempts-left">'+Number(s.attempts_left||0)+' de 3</b></div><div id="million-attempt-bars" class="row" style="gap:5px;margin:6px 0 10px">'+[0,1,2].map(i=>'<span style="height:7px;flex:1;border-radius:6px;background:'+(i<Number(s.attempts_left||0)?'var(--teal)':'var(--line)')+'"></span>').join('')+'</div><label for="million-user-answer">Tu respuesta</label><input id="million-user-answer" maxlength="200" placeholder="Escribe tu respuesta" '+(Number(s.attempts_left||0)===0?'disabled':'')+'><button type="button" id="million-submit" onclick="kingoMillionAnswer()" '+(Number(s.attempts_left||0)===0?'disabled':'')+'>'+(Number(s.attempts_left||0)===0?'Vuelve mañana':'Enviar respuesta')+'</button><p id="million-user-status" class="mute" aria-live="polite">Tienes 3 oportunidades por día. Se renuevan a medianoche (hora Colombia). Solo el primer acierto gana.</p></div>')+recentBanner(s.recent_winner,s.id)+'</section>';
 }
 let userLoadPending=false;
 async function userLoad(){
  const c=ctx(),host=$('million-user');
  if(!host||userLoadPending)return;
  if(!c?.S?.ced||!c?.S?.clave){host.textContent='No se pudo identificar tu sesión. Cierra sesión e ingresa nuevamente para cargar el acertijo.';return;}
  userLoadPending=true;
  try{
   if(typeof rpc!=='function')throw new Error('El servicio de KINGO aún no está disponible. Recarga la página.');
   let timeoutId;
   const timeout=new Promise((_,reject)=>{timeoutId=setTimeout(()=>reject(new Error('El servidor tardó más de 15 segundos en responder. Intenta recargar la Sala de juegos.')),15000);});
   let s;
   try{s=await Promise.race([rpc('kingo_acertijo_usuario_estado',{p_ced:c.S.ced,p_clave:c.S.clave}),timeout]);}
   finally{clearTimeout(timeoutId);}
   if(!s||typeof s!=='object')throw new Error('El servidor no devolvió la información del acertijo.');
   const current=$('million-user');if(current)current.outerHTML=render(s);activeId=s.id||null;
   const recent=s.recent_winner;if(recent?.name&&recent.id!==lastWinner){lastWinner=recent.id;window.kingoNotify?.('🏆 ¡Acertijo resuelto!',recent.name+' ganó La pregunta del millón.','success','', 'million-winner-'+recent.id,30000);}
   if(recent?.cedula&&String(recent.cedula)===String(c.S.ced))shareData={name:recent.name,points:recent.points,title:recent.title};
   if(s.winner_cedula&&String(s.winner_cedula)===String(c.S.ced))shareData={name:s.winner_name,points:s.points,title:s.title};
  }catch(e){const current=$('million-user');if(current)current.textContent='No se pudo cargar el acertijo: '+(e.message||'Error');}
  finally{userLoadPending=false;}
 }
 async function answer(){
  const c=ctx(),input=$('million-user-answer'),btn=$('million-submit'),status=$('million-user-status');if(!c?.S?.ced||!activeId||!input?.value.trim())return;
  if(btn){btn.disabled=true;btn.textContent='Validando…';}if(status)status.textContent='Validando tu respuesta…';
  try{const r=await rpc('kingo_acertijo_responder',{p_ced:c.S.ced,p_clave:c.S.clave,p_id:activeId,p_respuesta:input.value.trim()});
   if(r.won){shareData={name:r.winner_name,points:r.points,title:r.challenge_title};window.kingoNotify?.('🎉 ¡Lo lograste!','Ganaste '+Number(r.points||0)+' puntos KINGO.','success');try{await window.__kingoSb?.channel('kingo-pregunta-millon-v1').send({type:'broadcast',event:'million_winner',payload:{id:activeId,name:r.winner_name,points:r.points}});}catch(e){}await userLoad();}
   else if(r.closed){if(status)status.textContent='El desafío ya fue resuelto por '+(r.winner_name||'otra persona')+'.';await userLoad();}
   else{const left=Number(r.attempts_left||0);if(status){status.textContent=(left===0?'❌ RESPUESTA INCORRECTA. ':'❌ RESPUESTA INCORRECTA. ')+(r.message||'Esa no es la respuesta.')+' Te '+(left===1?'queda ':'quedan ')+left+' '+(left===1?'oportunidad.':'oportunidades.');status.style.cssText='margin-top:12px;padding:12px;border-radius:10px;background:rgba(190,45,45,.12);border:1px solid rgba(190,45,45,.45);color:var(--text);font-weight:700';}input.value='';const counter=$('million-attempts-left');if(counter)counter.textContent=left+' de 3';const bars=$('million-attempt-bars');if(bars)bars.innerHTML=[0,1,2].map(i=>'<span style="height:7px;flex:1;border-radius:6px;background:'+(i<left?'var(--teal)':'var(--line)')+'"></span>').join('');if(left===0){input.disabled=true;if(btn){btn.disabled=true;btn.textContent='Sin oportunidades';}}}
  }catch(e){if(status){status.textContent='⚠️ No se pudo validar tu respuesta: '+(e.message||'Inténtalo nuevamente.');status.style.cssText='margin-top:12px;padding:12px;border-radius:10px;background:rgba(190,130,20,.12);border:1px solid rgba(190,130,20,.45);color:var(--text);font-weight:600';}}
  finally{if(btn){btn.disabled=false;btn.textContent='Enviar respuesta';}}
 }
 async function share(){
  const d=shareData||{};if(!d.name)return;
  const c=document.createElement('canvas');c.width=1200;c.height=630;const g=c.getContext('2d'),grad=g.createLinearGradient(0,0,1200,630);grad.addColorStop(0,'#142d55');grad.addColorStop(1,'#6650a0');g.fillStyle=grad;g.fillRect(0,0,1200,630);
  g.fillStyle='rgba(255,255,255,.12)';g.beginPath();g.arc(1050,65,260,0,Math.PI*2);g.fill();g.fillStyle='#fff';g.textAlign='center';g.font='700 34px Arial';g.fillText('KINGO · DESAFÍO ESPECIAL',600,115);g.font='800 62px Arial';g.fillText('¡RESOLVÍ EL ACERTIJO!',600,230);g.font='700 42px Arial';g.fillText(d.name,600,330);g.font='36px Arial';g.fillText(String(d.title||'La pregunta del millón').slice(0,46),600,405);g.font='700 38px Arial';g.fillText('+'+Number(d.points||0)+' PUNTOS KINGO',600,490);g.font='26px Arial';g.fillText('LA PREGUNTA DEL MILLÓN',600,560);
  const blob=await new Promise(r=>c.toBlob(r,'image/png'));if(!blob)return;
  try{if(navigator.clipboard?.write&&window.ClipboardItem){await navigator.clipboard.write([new ClipboardItem({'image/png':blob})]);window.kingoNotify?.('Imagen copiada','Pega tu logro en WhatsApp o Teams.','success');return;}}catch(e){}
  const url=URL.createObjectURL(blob),a=document.createElement('a');a.href=url;a.download='kingo-pregunta-del-millon.png';a.click();URL.revokeObjectURL(url);window.kingoNotify?.('Imagen preparada','Se descargó tu reconocimiento.','info');
 }
 function listen(){if(channel||!window.__kingoSb||!ctx()?.S?.ced)return;channel=window.__kingoSb.channel('kingo-pregunta-millon-v1').on('broadcast',{event:'million_winner'},({payload})=>{if(payload?.id){lastWinner=payload.name;window.kingoNotify?.('🏆 ¡Acertijo resuelto!',payload.name+' ganó La pregunta del millón.','success','', 'million-winner-'+payload.id,30000);userLoad();}}).subscribe();}
 async function userInit(){
   if(timer)clearInterval(timer);
   try{protectClueText();}catch(e){console.warn('[KINGO] No se pudo activar la protección de pistas:',e);}
   try{listen();}catch(e){console.warn('[KINGO] No se pudo activar la actualización en vivo del acertijo:',e);}
   await userLoad();
   timer=setInterval(()=>{if(document.visibilityState==='visible'&&$('million-user'))userLoad();},12000);
  }
 window.kingoMillionUserHtml=userHtml;window.kingoMillionUserInit=userInit;window.kingoMillionListen=listen;window.kingoMillionCleanup=()=>{if(timer)clearInterval(timer);timer=null;if(channel){window.__kingoSb?.removeChannel(channel);channel=null;}};
 window.kingoMillionAdminHtml=adminHtml;window.kingoMillionAdminInit=async()=>{try{await adminLoad();}catch(e){const h=$('million-list');if(h)h.textContent='No se pudo cargar: '+e.message;}};
 window.kingoMillionAddClue=()=>addClue();window.kingoMillionSave=save;window.kingoMillionEdit=edit;window.kingoMillionClear=clear;window.kingoMillionAnswer=answer;window.kingoMillionShare=share;window.kingoMillionRevealClue=revealClue;
})();
