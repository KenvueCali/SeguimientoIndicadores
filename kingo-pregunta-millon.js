/* La pregunta del millón · KINGO */
(function(){
 const $=id=>document.getElementById(id), esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const ctx=()=>window.getSalaJuegosContext?.()||null, rpc=(n,a)=>window.rpc(n,a);
 const iso=v=>v?new Date(v).toISOString():null, local=v=>{if(!v)return '';const d=new Date(v),z=n=>String(n).padStart(2,'0');return d.getFullYear()+'-'+z(d.getMonth()+1)+'-'+z(d.getDate())+'T'+z(d.getHours())+':'+z(d.getMinutes());};
 let challenges=[],activeId=null,timer=null,channel=null,lastWinner=null,shareData=null;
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
  '<div class="row"><div style="flex:1;min-width:220px"><label>Respuesta correcta (privada)</label><input id="million-answer" maxlength="200" value="'+esc(a.answer||'')+'" placeholder="Solo visible para el administrador"></div><div style="flex:1;min-width:220px"><label>Otras respuestas aceptadas (separadas por |)</label><input id="million-accepted" value="'+esc((a.accepted||[]).join(' | '))+'" placeholder="Variante 1 | Variante 2"></div></div>'+
  '<div class="row"><div style="flex:1;min-width:140px"><label>Premio en puntos</label><input id="million-points" type="number" min="0" max="1000000" value="'+Number(a.points||0)+'"></div><div style="flex:1;min-width:180px"><label>Inicio</label><input id="million-start" type="datetime-local" value="'+local(a.starts_at||new Date(Date.now()+3600000))+'"></div><div style="flex:1;min-width:180px"><label>Fin</label><input id="million-end" type="datetime-local" value="'+local(a.ends_at||new Date(Date.now()+86400000))+'"></div></div>'+
  '<div class="row"><b>Pistas programadas</b><button type="button" class="sec" onclick="kingoMillionAddClue()">＋ Agregar pista</button></div><div id="million-clues"></div>'+
  '<div class="row"><label>Estado</label><select id="million-status"><option value="borrador">Borrador</option><option value="programado">Programado</option><option value="cancelado">Cancelado</option></select><button type="button" id="million-save" onclick="kingoMillionSave()">Guardar acertijo</button></div><p id="million-save-status" class="mute" aria-live="polite">Las pistas se publican automáticamente a la hora programada.</p></div>';
 }
 function adminHtml(){return '<section id="million-admin"><div class="card" style="background:linear-gradient(120deg,#172f59,#6650a0);color:white;border:0"><span>DESAFÍO ESPECIAL · KINGO</span><h2 style="color:white;margin:5px 0">LA PREGUNTA DEL MILLÓN</h2><p style="margin:0;color:#eee7ff">Tú redactas el acertijo, la respuesta y cada pista. KINGO gestiona la publicación y el ganador.</p></div>'+form()+'<div class="card"><h3>Historial de desafíos</h3><div id="million-list" class="mute">Cargando…</div></div></section>';}
 async function adminLoad(){
  const c=ctx();if(!c?.S?.a)return;
  const data=await rpc('kingo_acertijo_admin_estado',{p_admin:c.S.clave});challenges=data?.challenges||[];
  const host=$('million-list');if(!host)return;
  host.innerHTML=challenges.length?challenges.map(a=>'<div style="padding:12px 0;border-bottom:1px solid var(--line)"><div class="row"><b>'+esc(a.title)+'</b><span class="tag">'+esc(a.status)+'</span></div><p class="mute">'+esc(a.question)+'</p><div class="row"><span class="mute">'+Number(a.points)+' pts · '+(a.clues||[]).length+' pistas · '+(a.attempts||[]).length+' participantes</span><span>'+(a.winner_name?'🏆 '+esc(a.winner_name):'Sin ganador')+'</span><button type="button" class="sec" data-id="'+esc(a.id)+'" onclick="kingoMillionEdit(this.dataset.id)">Editar</button></div></div>').join(''):'Aún no hay acertijos creados.';
 }
 async function save(){
  const c=ctx(),status=$('million-save-status'),say=t=>{if(status)status.textContent=t;};
  if(!c?.S?.a)return;
  const title=$('million-title').value.trim(),question=$('million-question').value.trim(),answer=$('million-answer').value.trim(),points=Number($('million-points').value),start=$('million-start').value,end=$('million-end').value;
  const rows=[...document.querySelectorAll('#million-clues [data-clue]')],clues=rows.map((r,i)=>({order:i+1,text:r.querySelector('textarea').value.trim(),publish_at:iso(r.querySelector('input').value)}));
  if(!title||!question||!answer||!start||!end){say('Completa el nombre, acertijo, respuesta y vigencia.');return;}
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
 function edit(id){const a=challenges.find(x=>x.id===id);if(!a)return;const e=$('million-editor');if(e)e.outerHTML=form(a);$('million-status').value=['borrador','cancelado'].includes(a.status)?a.status:'programado';(a.clues||[]).forEach(p=>addClue(p.text,p.publish_at));}
 function clear(){const e=$('million-editor');if(e)e.outerHTML=form();}
 function userHtml(){return '<section id="million-user" class="card"><p class="mute">Cargando La pregunta del millón…</p></section>';}
 function recentBanner(w,currentId=null){if(!w?.name||String(w.id)===String(currentId))return '';const own=String(w.cedula)===String(ctx()?.S?.ced);return '<div class="card" style="text-align:center;margin-top:12px"><b>🏆 Ganador reciente de La pregunta del millón</b><p style="margin:5px 0"><b>'+esc(w.name)+'</b> · '+Number(w.points||0)+' puntos</p>'+(own?'<button type="button" onclick="kingoMillionShare()">Compartir mi logro</button>':'')+'</div>';}
 function render(s){
  if(!s||(!s.available&&!s.scheduled&&!s.winner_name&&!s.finished))return '<section id="million-user" class="card"><span class="tag">KINGO · DESAFÍO ESPECIAL</span><h2 style="margin:7px 0">LA PREGUNTA DEL MILLÓN</h2><p class="mute">Pronto habrá un nuevo acertijo. Mantente atento a la Sala de juegos.</p>'+recentBanner(s?.recent_winner)+'</section>';
  const c=ctx(),isWinner=!!s.winner_cedula&&String(s.winner_cedula)===String(c?.S?.ced),closed=!!s.winner_name||!!s.finished,clues=s.clues||[];
  return '<section id="million-user" class="card" style="border:1px solid rgba(101,84,164,.35);background:linear-gradient(145deg,rgba(101,84,164,.07),var(--card))"><div class="row"><span class="tag">DESAFÍO ESPECIAL · KINGO</span><span class="live-pill">'+(closed?'DESAFÍO CERRADO':s.scheduled?'PRÓXIMAMENTE':'EN JUEGO')+'</span></div><h2 style="font-size:1.65rem;margin:9px 0 3px">LA PREGUNTA DEL MILLÓN</h2><h3>'+esc(s.title||'')+'</h3><p>'+esc(s.question||'')+'</p><div class="row"><span class="tag">🏆 Premio: '+Number(s.points||0)+' puntos</span><span class="mute">Finaliza '+new Date(s.ends_at).toLocaleString('es-CO')+'</span></div>'+
  (s.scheduled?'<p class="mute">El desafío comenzará automáticamente a la hora indicada.</p>':'')+
  '<div class="card" style="margin:12px 0"><b>💡 Pistas reveladas</b>'+(clues.length?clues.map((x,i)=>'<p><b>Pista '+(i+1)+':</b> '+esc(x.text)+'</p>').join(''):'<p class="mute">Las pistas aparecerán automáticamente según el horario.</p>')+'</div>'+
  (s.winner_name?'<div class="card" style="text-align:center"><div style="font-size:2rem">🏆</div><h3>¡Tenemos ganador!</h3><b>'+esc(s.winner_name)+'</b><p class="mute">Ha resuelto el acertijo y ganó '+Number(s.points||0)+' puntos KINGO.</p>'+(isWinner?'<button type="button" onclick="kingoMillionShare()">Compartir logro</button>':'')+'</div>':
  s.finished?'<p class="mute">El tiempo terminó. El desafío se cerró sin ganador.</p>':
  s.scheduled?'':'<div><div class="row"><b>Tus oportunidades</b><b>'+Number(s.attempts_left||0)+' de 3</b></div><div class="row" style="gap:5px;margin:6px 0 10px">'+[0,1,2].map(i=>'<span style="height:7px;flex:1;border-radius:6px;background:'+(i<Number(s.attempts_left||0)?'var(--teal)':'var(--line)')+'"></span>').join('')+'</div><label for="million-user-answer">Tu respuesta</label><input id="million-user-answer" maxlength="200" placeholder="Escribe tu respuesta" '+(Number(s.attempts_left||0)===0?'disabled':'')+'><button type="button" id="million-submit" onclick="kingoMillionAnswer()" '+(Number(s.attempts_left||0)===0?'disabled':'')+'>Enviar respuesta</button><p id="million-user-status" class="mute" aria-live="polite">Tienes tres oportunidades. Solo el primer acierto gana.</p></div>')+recentBanner(s.recent_winner,s.id)+'</section>';
 }
 async function userLoad(){
  const c=ctx();if(!c?.S?.ced)return;
  try{const s=await rpc('kingo_acertijo_usuario_estado',{p_ced:c.S.ced,p_clave:c.S.clave});const host=$('million-user');if(host)host.outerHTML=render(s);activeId=s.id||null;
   const recent=s.recent_winner;if(recent?.name&&recent.id!==lastWinner){lastWinner=recent.id;window.kingoNotify?.('🏆 ¡Acertijo resuelto!',recent.name+' ganó La pregunta del millón.','success','', 'million-winner-'+recent.id,30000);}
   if(recent?.cedula&&String(recent.cedula)===String(c.S.ced))shareData={name:recent.name,points:recent.points,title:recent.title};
   if(s.winner_cedula&&String(s.winner_cedula)===String(c.S.ced))shareData={name:s.winner_name,points:s.points,title:s.title};
  }catch(e){const host=$('million-user');if(host)host.textContent='No se pudo cargar el acertijo: '+e.message;}
 }
 async function answer(){
  const c=ctx(),input=$('million-user-answer'),btn=$('million-submit'),status=$('million-user-status');if(!c?.S?.ced||!activeId||!input?.value.trim())return;
  if(btn){btn.disabled=true;btn.textContent='Validando…';}if(status)status.textContent='Validando tu respuesta…';
  try{const r=await rpc('kingo_acertijo_responder',{p_ced:c.S.ced,p_clave:c.S.clave,p_id:activeId,p_respuesta:input.value.trim()});
   if(r.won){shareData={name:r.winner_name,points:r.points,title:r.challenge_title};window.kingoNotify?.('🎉 ¡Lo lograste!','Ganaste '+Number(r.points||0)+' puntos KINGO.','success');try{await window.__kingoSb?.channel('kingo-pregunta-millon-v1').send({type:'broadcast',event:'million_winner',payload:{id:activeId,name:r.winner_name,points:r.points}});}catch(e){}await userLoad();}
   else if(r.closed){if(status)status.textContent='El desafío ya fue resuelto por '+(r.winner_name||'otra persona')+'.';await userLoad();}
   else{if(status)status.textContent=r.message+' Te quedan '+r.attempts_left+' oportunidades.';input.value='';await userLoad();}
  }catch(e){if(status)status.textContent=e.message||'No se pudo validar.';}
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
 async function userInit(){if(timer)clearInterval(timer);listen();await userLoad();timer=setInterval(()=>{if(document.visibilityState==='visible'&&$('million-user'))userLoad();},12000);}
 window.kingoMillionUserHtml=userHtml;window.kingoMillionUserInit=userInit;window.kingoMillionListen=listen;window.kingoMillionCleanup=()=>{if(timer)clearInterval(timer);timer=null;if(channel){window.__kingoSb?.removeChannel(channel);channel=null;}};
 window.kingoMillionAdminHtml=adminHtml;window.kingoMillionAdminInit=async()=>{try{await adminLoad();}catch(e){const h=$('million-list');if(h)h.textContent='No se pudo cargar: '+e.message;}};
 window.kingoMillionAddClue=()=>addClue();window.kingoMillionSave=save;window.kingoMillionEdit=edit;window.kingoMillionClear=clear;window.kingoMillionAnswer=answer;window.kingoMillionShare=share;
})();
