/* Ruleta Diaria KINGO · interfaz conectada a RPC */
(function(){
 'use strict';
 const $=id=>document.getElementById(id), esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const rpc=(n,a)=>window.rpc(n,a), teams=[['tradicional','Tradicional'],['social','Social'],['general','Operación']];
 const types=[['puntos','Gana puntos'],['perder_puntos','Pierde puntos'],['giro_extra','Giro adicional'],['reto','Reto especial'],['beneficio','Beneficio temporal'],['perder_beneficio','Pierde un beneficio'],['sin_premio','Sin premio']];
 const S={user:null,admin:null,userState:null,adminState:null,spinning:false,wheelRotation:0,editPrize:null,editChallenge:null};
 function css(){if($('rd-style'))return;const st=document.createElement('style');st.id='rd-style';st.textContent='.rd-wrap{display:grid;gap:14px}.rd-hero{border-radius:20px;padding:22px;background:linear-gradient(135deg,#17294d,#46366f 65%,#8c5b9e);color:#fff;display:grid;grid-template-columns:minmax(0,1fr) auto;gap:18px;align-items:center;overflow:hidden}.rd-hero h2{margin:4px 0 8px;font-size:clamp(1.3rem,3vw,2rem)}.rd-hero p{margin:0;color:#e3e7f6}.rd-wheel-area{display:grid;place-items:center;gap:12px;padding:14px}.rd-wheel-shell{position:relative;width:min(310px,70vw);aspect-ratio:1;display:grid;place-items:center}.rd-pointer{position:absolute;z-index:5;left:50%;top:-4px;transform:translateX(-50%);width:0;height:0;border-left:17px solid transparent;border-right:17px solid transparent;border-top:35px solid #f8e5a9;border-bottom:0;filter:drop-shadow(0 3px 3px #0008);pointer-events:none}.rd-wheel{width:100%;height:100%;aspect-ratio:1;border-radius:50%;border:9px solid #f5d98b;box-shadow:0 12px 35px #101b3b55;position:relative;transition:transform 4.8s cubic-bezier(.12,.72,.12,1);will-change:transform;box-sizing:border-box}.rd-wheel:before{content:"";position:absolute;inset:23%;border-radius:50%;background:radial-gradient(circle at 35% 30%,#fff,#e9e9f0 75%);box-shadow:0 3px 16px #14213d35;border:4px solid #d7b65e}.rd-wheel-center{position:absolute;inset:0;display:grid;place-items:center;z-index:2;pointer-events:none}.rd-wheel-center b{font-size:1rem;color:#1c2948;letter-spacing:.08em}.rd-result-overlay{position:fixed;inset:0;z-index:100000;display:grid;place-items:center;padding:18px;background:rgba(10,17,35,.72);backdrop-filter:blur(5px);animation:rd-overlay-in .22s ease-out both}.rd-result-modal{width:min(420px,94vw);background:var(--card,#fff);color:var(--text,#202638);border:1px solid #e6d39c;border-radius:22px;padding:22px;box-shadow:0 24px 80px #0007;text-align:center;animation:rd-pop .28s ease-out}.rd-result-modal .rd-result{margin:14px 0;text-align:left}.rd-result-modal h2{margin:0 0 8px;font-size:1.45rem}.rd-result-close{border:0;border-radius:999px;padding:12px 25px;font-weight:850;background:linear-gradient(135deg,#e7bd5a,#f5d98b);color:#2a2440;cursor:pointer}@keyframes rd-pop{from{opacity:0;transform:translateY(12px) scale(.96)}to{opacity:1;transform:translateY(0) scale(1)}}@keyframes rd-overlay-in{from{opacity:0}to{opacity:1}}@media(prefers-reduced-motion:reduce){.rd-wheel{transition:none!important}.rd-result-modal,.rd-result-overlay{animation:none!important}}.rd-spin-btn{min-width:190px;padding:13px 24px!important;border-radius:999px!important;font-weight:900!important;background:linear-gradient(135deg,#e7bd5a,#f5d98b)!important;color:#2a2440!important;border:0!important}.rd-stat-row{display:grid;grid-template-columns:repeat(2,minmax(112px,1fr));gap:8px;min-width:min(100%,250px)}.rd-stat{padding:12px 14px;border:1px solid #e2d7b8;border-radius:13px;background:#fffdf7;min-width:0;text-align:center;color:#26334a;box-shadow:0 2px 8px rgba(12,20,40,.12)}.rd-stat b{display:block;font-size:1.5rem;line-height:1.2;font-weight:950;color:#17243b}.rd-stat small{display:block;color:#46536a;font-size:.78rem;font-weight:800;margin-top:4px;letter-spacing:.025em}.rd-prize-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:9px;margin-top:10px}.rd-prize-item{display:flex;gap:10px;align-items:flex-start;padding:11px;border:1px solid var(--line);border-radius:12px;background:var(--card)}.rd-prize-swatch{width:17px;height:17px;flex:0 0 17px;border-radius:50%;border:2px solid #fff;box-shadow:0 0 0 1px #0002;margin-top:2px}.rd-prize-item b{display:block}.rd-prize-item small{display:block;color:var(--mute);margin-top:3px}.rd-result{border:1px solid #d8c58d;background:linear-gradient(135deg,rgba(236,195,96,.16),rgba(118,100,186,.08));border-radius:14px;padding:15px}.rd-result h3{margin:0 0 5px}.rd-list{display:grid;gap:8px}.rd-row{border:1px solid var(--line);border-radius:12px;padding:12px;background:var(--card)}.rd-row .rd-meta,.rd-muted{font-size:.8rem;color:var(--mute);margin-top:4px}.rd-admin-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}.rd-field{display:grid;gap:5px;margin:8px 0}.rd-field label{font-size:.82rem;font-weight:750}.rd-field input,.rd-field select,.rd-field textarea{width:100%;box-sizing:border-box}.rd-checks{display:flex;gap:12px;flex-wrap:wrap}.rd-checks label{display:flex;align-items:center;gap:6px;font-weight:600}.rd-checks input{width:auto}.rd-prob{height:8px;border-radius:20px;background:var(--line);overflow:hidden;margin-top:7px}.rd-prob i{display:block;height:100%;background:linear-gradient(90deg,#4ca69d,#8b73c8)}.rd-table{width:100%;border-collapse:collapse;font-size:.84rem}.rd-table th,.rd-table td{padding:9px 7px;border-bottom:1px solid var(--line);text-align:left;vertical-align:top}.rd-table th{color:var(--mute);font-size:.74rem}.rd-actions{display:flex;gap:7px;flex-wrap:wrap;margin-top:9px}.rd-status{padding:10px 12px;border-radius:10px;background:var(--bg);border:1px solid var(--line);margin:8px 0}.rd-accordion{border:1px solid var(--line);border-radius:13px;background:var(--card);overflow:hidden;margin:10px 0}.rd-accordion summary{cursor:pointer;padding:14px;font-weight:850}.rd-accordion>div{padding:0 14px 14px}@media(max-width:680px){.rd-hero{grid-template-columns:1fr}.rd-admin-grid{grid-template-columns:1fr}.rd-table{font-size:.75rem}}';document.head.appendChild(st);}
 function ok(msg){if(typeof window.notify==='function')window.notify('Ruleta Diaria KINGO',msg,'success');else alert(msg);}
 function fail(e){alert(e?.message||String(e||'Ocurrió un error'));}
 function date(v){if(!v)return '';const d=new Date(v);return Number.isNaN(d.getTime())?'':d.toLocaleString('es-CO',{dateStyle:'short',timeStyle:'short'});}
 function userHtml(){return '<div id="rd-user-root" class="rd-wrap"><div class="card"><p class="mute">Cargando tu oportunidad diaria…</p></div></div>';}
 async function userInit(session){css();S.user=session;S.spinning=false;try{S.userState=await rpc('ruleta_mi_estado',{p_ced:session.ced,p_clave:session.clave});renderUser();}catch(e){const r=$('rd-user-root');if(r)r.innerHTML='<div class="card"><h3>No pudimos cargar la ruleta</h3><p class="mute">'+esc(e.message)+'</p></div>';}}
 function gradient(items){const colors=['#e8b74b','#49a9a0','#7564ba','#d77765','#6b8dc6','#d49b6a','#4e8d7e','#9b78ad'];const count=Math.max(1,items.length),step=100/count;return 'conic-gradient('+items.map((x,i)=>{const a=i*step,b=(i+1)*step;return colors[i%colors.length]+' '+a+'% '+b+'%';}).join(',')+')';}
 function prizeDescription(p){
  const v=Math.max(0,Number(p.valor||0)),t=String(p.tipo||'');
  if(t==='puntos')return 'Gana +'+v+' puntos';
  if(t==='perder_puntos')return 'Puedes perder hasta '+v+' puntos';
  if(t==='giro_extra')return 'Giro adicional que se suma a tus oportunidades gratuitas';
  if(t==='reto')return 'Reto especial · puntos al completar y aprobar';
  if(t==='beneficio')return 'Beneficio temporal'+(p.duracion_horas?' · '+p.duracion_horas+' horas':'');
  if(t==='perder_beneficio')return 'Puedes perder un beneficio temporal';
  if(t==='sin_premio')return 'Este resultado no entrega premio';
  return typeName(t);
 }
 function prizeListHtml(items){
  const colors=['#e8b74b','#49a9a0','#7564ba','#d77765','#6b8dc6','#d49b6a','#4e8d7e','#9b78ad'];
  if(!items.length)return '';
  return '<section class="rd-accordion" style="padding:14px"><b>¿Qué puedes ganar o encontrar?</b><p class="rd-muted">Estos son los posibles resultados de la ruleta. Los porcentajes de probabilidad no se muestran.</p><div class="rd-prize-grid">'+items.map((p,i)=>'<div class="rd-prize-item"><span class="rd-prize-swatch" style="background:'+colors[i%colors.length]+'"></span><div><b>'+esc(p.nombre||'Premio')+'</b><small>'+esc(prizeDescription(p))+'</small>'+(p.descripcion?'<small>'+esc(p.descripcion)+'</small>':'')+'</div></div>').join('')+'</div></section>';
 }
 function resultHtml(sp,extraAvailable=false){const r=sp.resultado||{},d=Number(sp.puntos_delta||0),t=String(r.tipo||'');const lost=t==='perder_puntos'||t==='perder_beneficio'||d<0,noPrize=t==='sin_premio';const headline=lost?'Este giro tuvo una consecuencia':noPrize?'Esta vez no ganaste un premio':'¡Ganaste!';const detail=lost?(t==='perder_puntos'?'Perdiste puntos.':t==='perder_beneficio'?'Perdiste un beneficio.':'El resultado descontó puntos.'):noPrize?'La ruleta no asignó un premio en este giro.':(r.descripcion||'Tu premio quedó registrado.');return '<div class="rd-result"><h3>'+headline+'</h3><div><b>'+esc(r.nombre||'Resultado')+'</b></div><div>'+esc(detail)+'</div>'+(d?'<b style="display:block;margin-top:7px">'+(d>0?'+':'')+d+' puntos</b>':'')+(r.detalle_aplicacion?'<p class="rd-muted">'+esc(r.detalle_aplicacion)+'</p>':'')+(r.tipo==='giro_extra'?'<div class="rd-muted" style="margin-top:7px">🎡 Giro adicional obtenido. Se suma a tus giros gratuitos y puedes usarlo aunque ya hayas agotado tus oportunidades diarias.</div>':'')+'</div>'; }
 function renderUser(){const root=$('rd-user-root');if(!root||!S.userState)return;const s=S.userState,spins=s.spins||[],wheel=s.wheel||[];let status='';
  if(!s.eligible)status='<div class="rd-status">Esta jornada no está habilitada para tu equipo.</div>';
  else if(!s.publicada)status='<div class="rd-status">🎡 La próxima oportunidad está en preparación. Vuelve pronto.</div>';
  else if(s.pausada)status='<div class="rd-status">⏸️ La ruleta está temporalmente pausada. '+esc(s.pausa_motivo||'El administrador está revisando la disponibilidad.')+'</div>';
  else if(!s.open)status='<div class="rd-status">🕒 Ventana diaria: '+esc(String(s.hora_apertura||'').slice(0,5))+' a '+esc(String(s.hora_cierre||'').slice(0,5))+' · '+esc(s.zona_horaria||'America/Bogota')+'</div>';
  else if(!s.can_spin)status='<div class="rd-status">✓ Ya utilizaste tu oportunidad de hoy. '+(s.extra_spin_available?'Tienes un giro adicional disponible.':'Vuelve mañana para participar de nuevo.')+'</div>';
  const reportedUsed=Number(s.spins_used), used=Math.max(0,Number.isFinite(reportedUsed)?reportedUsed:0,spins.length), reportedMax=Number(s.max_spins), max=Math.max(1,Number.isFinite(reportedMax)&&reportedMax>0?reportedMax:2);
  const baseUsed=Math.max(0,Number(s.base_spins_used??used));
  const remaining=Math.max(0,Number(s.free_spins_remaining??(max-baseUsed)));
  const extraAvailable=!!s.extra_spin_available;
  const canSpin=!!s.can_spin&&(remaining>0||extraAvailable||Number(s.puntos_disponibles||0)>=300);
  const paidSpin=remaining===0&&!extraAvailable;
  const puntosActuales=Math.max(0,Number(s.puntos_disponibles||0));
  const puntosFaltantes=Math.max(0,300-puntosActuales);
  const necesitaPuntos=s.publicada&&s.eligible&&s.open&&paidSpin&&puntosFaltantes>0;
  const puntosCallout=necesitaPuntos?'<div class="rd-status" style="border-color:#e2c36d;background:linear-gradient(135deg,rgba(236,195,96,.18),rgba(118,100,186,.08));padding:16px"><b>✨ ¡Te faltan '+puntosFaltantes+' puntos KINGO para volver a girar!</b><p style="margin:7px 0">Tienes '+puntosActuales+' puntos y el siguiente giro cuesta 300. Completa misiones para conseguir los puntos que necesitas.</p><button type="button" class="rd-spin-btn" style="min-width:0;margin-top:5px" onclick="setUserTab(\'misiones\')">🎯 IR A HACER MISIONES</button></div>':'';
  const wheelBox=s.publicada&&s.eligible&&wheel.length?'<div class="rd-wheel-area"><div class="rd-wheel-shell"><div class="rd-pointer" aria-hidden="true"></div><div class="rd-wheel" id="rd-wheel" style="background:'+gradient(wheel)+';transform:rotate('+S.wheelRotation+'deg)"><div class="rd-wheel-center"><b>KINGO</b></div></div></div><button type="button" class="rd-spin-btn" id="rd-spin" '+(!canSpin||S.spinning?'disabled':'')+' onclick="window.ruletaUserSpin()">🎡 '+(extraAvailable?'USAR GIRO EXTRA':paidSpin?'GIRAR POR 300 PUNTOS':'GIRAR AHORA')+'</button><div class="rd-muted">'+(paidSpin?'Saldo disponible: '+Number(s.puntos_disponibles||0)+' puntos KINGO. Este giro cuesta 300 puntos.':'Giros gratuitos disponibles: '+(remaining+(extraAvailable?1:0))+'.')+'</div></div>':'';
  // Las probabilidades y el catálogo de resultados solo son visibles en administración.
  root.innerHTML='<div class="rd-hero"><div><small style="letter-spacing:.15em;font-weight:900">TU OPORTUNIDAD DE HOY</small><h2>La suerte también se juega en KINGO</h2><p>Gira la ruleta y descubre tu resultado.</p></div><div class="rd-stat-row" aria-live="polite"><div class="rd-stat"><b>'+used+'</b><small>GIROS REALIZADOS HOY</small></div><div class="rd-stat"><b>'+(remaining+(extraAvailable?1:0))+'</b><small>GIROS GRATUITOS DISPONIBLES</small></div></div></div><p class="rd-muted">Tienes '+max+' giros gratuitos diarios. Si ganas “Gira de nuevo”, obtienes un giro adicional que no consume esas oportunidades. Puedes encadenar giros adicionales si vuelves a ganar este resultado. Cuando no tengas giros gratuitos ni un giro adicional pendiente, puedes girar por 300 puntos KINGO.</p>'+status+puntosCallout+wheelBox+prizeListHtml(wheel)+(spins.length?'<details class="rd-accordion" open><summary>Mis resultados de hoy ('+spins.length+')</summary><div class="rd-list">'+spins.map(resultHtml).join('')+'</div></details>':'');
 }
 function prepareSpinSound(){try{const AC=window.AudioContext||window.webkitAudioContext;if(!AC)return null;const ctx=new AC();if(ctx.state==='suspended')ctx.resume();return ()=>{try{const osc=ctx.createOscillator(),gain=ctx.createGain(),filter=ctx.createBiquadFilter();osc.type='sawtooth';osc.frequency.setValueAtTime(150,ctx.currentTime);osc.frequency.exponentialRampToValueAtTime(720,ctx.currentTime+3.7);filter.type='lowpass';filter.frequency.value=1100;gain.gain.setValueAtTime(.0001,ctx.currentTime);gain.gain.exponentialRampToValueAtTime(.055,ctx.currentTime+.12);gain.gain.setValueAtTime(.04,ctx.currentTime+3.4);gain.gain.exponentialRampToValueAtTime(.0001,ctx.currentTime+4.05);osc.connect(filter);filter.connect(gain);gain.connect(ctx.destination);osc.start();osc.stop(ctx.currentTime+4.1);osc.onended=()=>ctx.close().catch(()=>{});}catch(_){ctx.close().catch(()=>{});}};}catch(_){return null;}} 
 function showResultPopup(sp){const old=$('rd-result-overlay');if(old)old.remove();const r=sp.resultado||{},lost=r.tipo==='perder_puntos'||r.tipo==='perder_beneficio'||Number(sp.puntos_delta||0)<0,noPrize=r.tipo==='sin_premio';const heading=lost?'¡Oh, no!':noPrize?'¡Sigue intentando!':'¡Felicidades!';const overlay=document.createElement('div');overlay.id='rd-result-overlay';overlay.className='rd-result-overlay';overlay.setAttribute('role','dialog');overlay.setAttribute('aria-modal','true');overlay.innerHTML='<div class="rd-result-modal"><div style="font-size:2.2rem">'+(lost?'😮':noPrize?'🎡':'🎉')+'</div><h2>'+heading+'</h2>'+resultHtml(sp)+'<button type="button" class="rd-result-close" id="rd-result-close">CONTINUAR</button></div>';document.body.appendChild(overlay);$('rd-result-close').onclick=()=>overlay.remove();overlay.addEventListener('click',e=>{if(e.target===overlay)overlay.remove();});}
 function waitForWheel(wheel){
  if(!wheel)return Promise.resolve();
  const reduce=window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches;
  if(reduce)return Promise.resolve();
  return new Promise(resolve=>{
   let done=false,timer;
   const finish=()=>{if(done)return;done=true;clearTimeout(timer);wheel.removeEventListener('transitionend',onEnd);resolve();};
   const onEnd=e=>{if(e.target===wheel&&e.propertyName==='transform')finish();};
   wheel.addEventListener('transitionend',onEnd);
   timer=setTimeout(finish,5600);
  });
 }
 async function spin(){
  if(S.spinning||!S.user||!S.userState?.can_spin)return;
  const state=S.userState,last=(state.spins||[]).slice(-1)[0];
  const extraFrom=state.extra_spin_available&&last?last.id:null;
  const paidSpin=Number(state.free_spins_remaining??Math.max(0,Number(state.max_spins||2)-Number((state.base_spins_used??state.spins_used)||0)))===0&&!extraFrom;
  if(paidSpin){
   const balance=Number(state.puntos_disponibles||0);
   if(balance<300){alert('No tienes giros gratuitos disponibles ni los 300 puntos KINGO necesarios.');return;}
   if(!confirm('Este giro adicional cuesta 300 puntos KINGO. Tu saldo actual es '+balance+' puntos. ¿Deseas continuar?'))return;
  }
  const pendingKey='kingo_ruleta_pending_'+S.user.ced+'_'+state.fecha_local+'_'+(paidSpin?'paid':extraFrom?'extra':'free');
  let pending=null;try{pending=JSON.parse(sessionStorage.getItem(pendingKey)||'null');}catch(_){}
  if(!pending||pending.prior!==extraFrom){pending={key:crypto.randomUUID(),prior:extraFrom};sessionStorage.setItem(pendingKey,JSON.stringify(pending));}
  const key=pending.key;
  S.spinning=true;const button=$('rd-spin');if(button){button.disabled=true;button.textContent='La ruleta está girando…';}
  try{
   const res=await rpc('ruleta_girar',{p_ced:S.user.ced,p_clave:S.user.clave,p_idempotency:key,p_giro_extra_de:extraFrom,p_pagar_con_puntos:paidSpin});
   sessionStorage.removeItem(pendingKey);
   if(!res?.ok){
    S.userState=await rpc('ruleta_mi_estado',{p_ced:S.user.ced,p_clave:S.user.clave});
    S.spinning=false;renderUser();alert(res?.message||'La ruleta está pausada.');return;
   }
   const serverResult={resultado:res.resultado||{},puntos_delta:Number(res.puntos_delta||0)};
   const index=Math.max(0,Number(res.resultado?.indice||1)-1),items=state.wheel||[];
   const count=Math.max(1,items.length),segmentCenter=((index+.5)/count)*360;
   const desired=((360-segmentCenter)%360+360)%360,current=((S.wheelRotation%360)+360)%360;
   const target=S.wheelRotation+5*360+((desired-current+360)%360),wheel=$('rd-wheel');
   prepareSpinSound()?.();
   if(wheel){
    wheel.style.transition='none';wheel.style.transform='rotate('+S.wheelRotation+'deg)';
    void wheel.offsetWidth;wheel.style.transition='';
    requestAnimationFrame(()=>{wheel.style.transform='rotate('+target+'deg)';});
    await waitForWheel(wheel);S.wheelRotation=target;
   }
   await new Promise(resolve=>setTimeout(resolve,220));
   let refreshed=null;try{refreshed=await rpc('ruleta_mi_estado',{p_ced:S.user.ced,p_clave:S.user.clave});}catch(_){}
   if(refreshed)S.userState=refreshed;
   S.spinning=false;renderUser();
   const registered=(S.userState?.spins||[]).find(x=>x.id&&res.id&&String(x.id)===String(res.id));
   const latest=(S.userState?.spins||[]).slice(-1)[0];
   showResultPopup(registered||serverResult);
   try{await window.refreshKingoData?.();}catch(_){}
  }catch(e){
   S.spinning=false;fail(e);
   try{S.userState=await rpc('ruleta_mi_estado',{p_ced:S.user.ced,p_clave:S.user.clave});renderUser();}catch(_){}
  }
 }
 async function submitChallenge(id){const f=$('rd-ev-'+id);if(!f)return;try{await rpc('ruleta_reto_entregar',{p_ced:S.user.ced,p_clave:S.user.clave,p_reto_asignado:id,p_evidencia:f.value});alert('Evidencia enviada para revisión.');S.userState=await rpc('ruleta_mi_estado',{p_ced:S.user.ced,p_clave:S.user.clave});renderUser();}catch(e){fail(e);}}
 function adminHtml(){return '<div id="rd-admin-root" class="rd-wrap"><div class="card"><p class="mute">Cargando configuración…</p></div></div>';}
 async function adminInit(key){css();S.admin=key;try{S.adminState=await rpc('ruleta_admin_estado',{p_admin:key});renderAdmin();}catch(e){const r=$('rd-admin-root');if(r)r.innerHTML='<div class="card"><h3>Error al cargar la configuración</h3><p>'+esc(e.message)+'</p></div>';}}
 function teamChecks(selected){return '<div class="rd-checks">'+teams.map(t=>'<label><input type="checkbox" class="rd-team" value="'+t[0]+'" '+(selected.includes(t[0])?'checked':'')+'> '+t[1]+'</label>').join('')+'</div>';}
 function typeName(t){return (types.find(x=>x[0]===t)||[t,t])[1];}
 function renderAdmin(){const root=$('rd-admin-root');if(!root||!S.adminState)return;const d=S.adminState,c=d.config||{},ps=d.premios||[],cs=d.retos||[],hist=d.historial||[],pending=d.retos_pendientes||[],stats=d.estadisticas||[],selected=Array.isArray(c.equipos)?c.equipos:[];
  const phtml=ps.map(p=>'<div class="rd-row"><div style="display:flex;justify-content:space-between"><b>'+esc(p.nombre)+'</b><b>'+Number(p.probabilidad)+'%</b></div><div class="rd-meta">'+esc(typeName(p.tipo))+' · '+(p.stock==null?'Ilimitado':'Disponibles: '+p.stock)+' · '+(p.activo?'Activo':'Inactivo')+'</div><button class="sec" onclick="window.ruletaEditarPremio(\''+p.id+'\')">Editar</button></div>').join('');
  const chtml=cs.map(x=>'<div class="rd-row"><b>'+esc(x.titulo)+'</b> <span class="tag">'+(x.activo?'Activo':'Inactivo')+'</span><div class="rd-meta">'+x.puntos_recompensa+' puntos · '+x.duracion_horas+' horas · '+(x.limite_asignaciones==null?'Sin límite':x.limite_asignaciones+' asignaciones')+'</div><p>'+esc(x.descripcion||'')+'</p><button class="sec" onclick="window.ruletaEditarReto(\''+x.id+'\')">Editar</button></div>').join('');
  const hrows=hist.map(x=>'<tr><td>'+esc(date(x.creada_en))+'</td><td>'+esc(x.nombre||x.cedula)+'<br><small>'+esc(x.cedula)+'</small></td><td>'+x.numero_giro+'</td><td>'+esc(x.resultado?.nombre||'')+'</td><td>'+(Number(x.puntos_delta)>0?'+':'')+Number(x.puntos_delta||0)+'</td></tr>').join('');
  const pend=pending.map(x=>'<div class="rd-row"><b>'+esc(x.titulo)+'</b><div class="rd-meta">'+esc(x.nombre)+' · '+esc(x.cedula)+' · '+esc(date(x.vence_en))+'</div><p>'+esc(x.evidencia||'Sin evidencia')+'</p><label class="rd-field">Observación<input id="rd-fb-'+x.id+'"></label><div class="rd-actions"><button onclick="window.ruletaResolverReto(\''+x.id+'\',true)">Aprobar ('+x.puntos_recompensa+' pts)</button><button class="sec" onclick="window.ruletaResolverReto(\''+x.id+'\',false)">Rechazar</button></div></div>').join('');
  const live=c.publicada&&!c.pausada;
  root.innerHTML='<div class="rd-hero"><div><small style="letter-spacing:.15em;font-weight:900">CONTROL CENTER</small><h2>Ruleta Diaria KINGO</h2><p>Programa la jornada, administra los resultados y revisa cada participación.</p></div><div class="rd-stat-row"><div class="rd-stat"><b>'+Number(stats.participaciones||0)+'</b><small>Giros registrados</small></div><div class="rd-stat"><b>'+Number(stats.usuarios_participantes||0)+'</b><small>Participantes</small></div><div class="rd-stat"><b>'+Number(stats.puntos_netos||0)+'</b><small>Puntos netos</small></div></div></div>'+
  '<div class="rd-status"><b>Estado:</b> '+(c.pausada?'Pausada':c.publicada?'Publicada':c.activo?'En preparación':'Desactivada')+(c.pausa_motivo?' · '+esc(c.pausa_motivo):'')+'<div class="rd-actions">'+(live?'<button class="sec" onclick="window.ruletaPausar(true)">Pausar jornada</button>':c.publicada&&c.pausada?'<button onclick="window.ruletaPublicar()">Validar y publicar nueva versión</button><button class="sec" onclick="window.ruletaPausar(false)">Reanudar sin cambios</button>':'<button onclick="window.ruletaPublicar()">Validar y publicar</button>')+'</div></div>'+
  '<details class="rd-accordion" open><summary>1. Programación y participantes</summary><div><div class="rd-admin-grid"><label class="rd-field">Apertura<input id="rd-open" type="time" value="'+esc(String(c.hora_apertura||'08:00').slice(0,5))+'"></label><label class="rd-field">Cierre<input id="rd-close" type="time" value="'+esc(String(c.hora_cierre||'18:00').slice(0,5))+'"></label><label class="rd-field">Zona horaria<select id="rd-zone"><option value="America/Bogota" '+((c.zona_horaria||'America/Bogota')==='America/Bogota'?'selected':'')+'>Colombia · Bogotá</option><option value="America/New_York" '+(c.zona_horaria==='America/New_York'?'selected':'')+'>Este de EE. UU.</option><option value="America/Mexico_City" '+(c.zona_horaria==='America/Mexico_City'?'selected':'')+'>México</option></select></label><label class="rd-field">Máximo de giros gratuitos diarios<input id="rd-max" type="number" min="1" max="5" value="'+Number(c.max_giros_diarios||2)+'"></label></div><label class="rd-field">Participantes<select id="rd-audience" onchange="document.getElementById(\'rd-team-box\').style.display=this.value===\'equipos\'?\'block\':\'none\'"><option value="todos" '+(c.audiencia!=='equipos'?'selected':'')+'>Todos los usuarios registrados (excepto creadores)</option><option value="equipos" '+(c.audiencia==='equipos'?'selected':'')+'>Equipos seleccionados</option></select></label><div id="rd-team-box" style="display:'+(c.audiencia==='equipos'?'block':'none')+'">'+teamChecks(selected)+'</div><label class="rd-checks"><input id="rd-active" type="checkbox" '+(c.activo?'checked':'')+'> Jornada habilitada</label><button onclick="window.ruletaGuardarConfig()">Guardar programación</button><p class="rd-muted">La hora se interpreta en la zona seleccionada. Para modificar una jornada publicada, primero debes pausarla.</p></div></details>'+
  '<details class="rd-accordion"><summary>2. Premios y probabilidades</summary><div><div class="rd-status" id="rd-prob-summary">Probabilidades activas: '+ps.filter(x=>x.activo).reduce((a,x)=>a+Number(x.probabilidad||0),0).toFixed(3)+'% · Deben sumar exactamente 100%.<div id="rd-prob-preview" class="rd-muted" aria-live="polite" style="margin-top:6px">Calculando la suma con los cambios del formulario…</div></div><div class="rd-admin-grid"><label class="rd-field">Nombre<input id="rd-p-name" maxlength="80"></label><label class="rd-field">Tipo<select id="rd-p-type">'+types.map(x=>'<option value="'+x[0]+'">'+x[1]+'</option>').join('')+'</select></label><label class="rd-field">Puntos (ganar/perder)<input id="rd-p-value" type="number" min="0" max="100000" value="10"></label><label class="rd-field">Probabilidad (%)<input id="rd-p-prob" type="number" min=".001" max="100" step=".001"></label><label class="rd-field">Disponibilidad (vacío = ilimitada)<input id="rd-p-stock" type="number" min="0"></label><label class="rd-field">Nombre del beneficio<input id="rd-p-benefit"></label><label class="rd-field">Duración del beneficio (horas)<input id="rd-p-duration" type="number" min="0" max="8760" value="24"></label><label class="rd-field">Descripción<input id="rd-p-desc" maxlength="300"></label></div><label class="rd-checks"><input id="rd-p-active" type="checkbox" checked> Activo</label><div class="rd-actions"><button onclick="window.ruletaGuardarPremio()">Guardar resultado</button><button class="sec" onclick="window.ruletaLimpiarPremio()">Limpiar</button></div><div class="rd-list" style="margin-top:12px">'+(phtml||'<p class="rd-muted">Aún no hay resultados.</p>')+'</div></div></details>'+
  '<details class="rd-accordion"><summary>3. Catálogo de retos</summary><div><div class="rd-admin-grid"><label class="rd-field">Título<input id="rd-c-title" maxlength="100"></label><label class="rd-field">Puntos al aprobar<input id="rd-c-points" type="number" min="0" max="100000" value="0"></label><label class="rd-field">Duración (horas)<input id="rd-c-duration" type="number" min="1" max="720" value="24"></label><label class="rd-field">Máximo de asignaciones (vacío = ilimitado)<input id="rd-c-limit" type="number" min="1"></label><label class="rd-field">Descripción<textarea id="rd-c-desc" rows="2"></textarea></label><label class="rd-field">Instrucciones<textarea id="rd-c-instructions" rows="2"></textarea></label></div><label class="rd-checks"><input id="rd-c-active" type="checkbox" checked> Reto activo</label><div class="rd-actions"><button onclick="window.ruletaGuardarReto()">Guardar reto</button><button class="sec" onclick="window.ruletaLimpiarReto()">Limpiar</button></div><div class="rd-list" style="margin-top:12px">'+(chtml||'<p class="rd-muted">Catálogo vacío.</p>')+'</div></div></details>'+
  '<details class="rd-accordion"><summary>4. Retos enviados para validar ('+pending.length+')</summary><div class="rd-list">'+(pend||'<p class="rd-muted">No hay retos pendientes.</p>')+'</div></details>'+
  '<details class="rd-accordion"><summary>5. Historial de participaciones ('+hist.length+' recientes)</summary><div style="overflow:auto"><table class="rd-table"><thead><tr><th>Fecha</th><th>Usuario</th><th>Giro</th><th>Resultado</th><th>Δ puntos</th></tr></thead><tbody>'+hrows+'</tbody></table></div></details>';
  if(S.editPrize){const p=ps.find(x=>x.id===S.editPrize);if(p){$('rd-p-name').value=p.nombre;$('rd-p-type').value=p.tipo;$('rd-p-value').value=p.valor;$('rd-p-prob').value=p.probabilidad;$('rd-p-stock').value=p.stock??'';$('rd-p-benefit').value=p.beneficio_nombre||'';$('rd-p-duration').value=p.duracion_horas||0;$('rd-p-desc').value=p.descripcion||'';$('rd-p-active').checked=!!p.activo;}}
  if(S.editChallenge){const x=cs.find(y=>y.id===S.editChallenge);if(x){$('rd-c-title').value=x.titulo;$('rd-c-points').value=x.puntos_recompensa;$('rd-c-duration').value=x.duracion_horas;$('rd-c-limit').value=x.limite_asignaciones??'';$('rd-c-desc').value=x.descripcion||'';$('rd-c-instructions').value=x.instrucciones||'';$('rd-c-active').checked=!!x.activo;}}
  ['rd-p-prob','rd-p-active'].forEach(id=>$(id)?.addEventListener('input',updateProbabilityPreview));$('rd-p-active')?.addEventListener('change',updateProbabilityPreview);updateProbabilityPreview();
 }
 async function refreshAdmin(){S.adminState=await rpc('ruleta_admin_estado',{p_admin:S.admin});renderAdmin();}
 async function saveConfig(){try{await rpc('ruleta_admin_configurar',{p_admin:S.admin,p_activo:$('rd-active').checked,p_hora_apertura:$('rd-open').value,p_hora_cierre:$('rd-close').value,p_zona_horaria:$('rd-zone').value,p_audiencia:$('rd-audience').value,p_equipos:Array.from(document.querySelectorAll('.rd-team:checked')).map(x=>x.value),p_max_giros:Number($('rd-max').value)});alert('Programación guardada.');await refreshAdmin();}catch(e){fail(e);}}
 function probabilityTotals(){
  const ps=S.adminState?.premios||[];
  const base=ps.filter(p=>p.activo&&String(p.id)!==String(S.editPrize||'')).reduce((a,p)=>a+Math.round(Number(p.probabilidad||0)*1000),0);
  const raw=$('rd-p-prob')?.value;
  const hasValue=raw!==''&&raw!=null&&Number.isFinite(Number(raw));
  const include=$('rd-p-active')?.checked&&hasValue;
  const projected=base+(include?Math.round(Number(raw)*1000):0);
  return {current:ps.filter(p=>p.activo).reduce((a,p)=>a+Math.round(Number(p.probabilidad||0)*1000),0)/1000,projected:projected/1000,complete:Math.abs(projected-100000)<=0};
 }
 function updateProbabilityPreview(){
  const el=$('rd-prob-preview');if(!el)return;
  const t=probabilityTotals(),fmt=n=>n.toFixed(3).replace(/\\.?0+$/,'');
  const diff=100-t.projected;
  if(t.complete){el.innerHTML='<b style="color:#18845b">✓ La suma proyectada queda en 100%.</b> Puedes guardar y publicar cuando corresponda.';}
  else if(diff>0){el.innerHTML='<b style="color:#a66a00">Faltan '+fmt(diff)+'% para llegar al 100%.</b> Total con este cambio: '+fmt(t.projected)+'%.';}
  else{el.innerHTML='<b style="color:#b44343">Hay un exceso de '+fmt(Math.abs(diff))+'%.</b> Total con este cambio: '+fmt(t.projected)+'%.';}
 }
 async function savePrize(){
  const button=document.querySelector('#rd-admin-root button[onclick="window.ruletaGuardarPremio()"]');
  const payload={p_admin:S.admin,p_id:S.editPrize,p_nombre:$('rd-p-name').value,p_descripcion:$('rd-p-desc').value,p_tipo:$('rd-p-type').value,p_valor:Number($('rd-p-value').value||0),p_probabilidad:Number($('rd-p-prob').value),p_stock:$('rd-p-stock').value===''?null:Number($('rd-p-stock').value),p_beneficio_nombre:$('rd-p-benefit').value,p_beneficio_descripcion:$('rd-p-desc').value,p_duracion_horas:Number($('rd-p-duration').value||0),p_activo:$('rd-p-active').checked};
  if(!payload.p_nombre.trim()||!Number.isFinite(payload.p_probabilidad)||payload.p_probabilidad<=0||payload.p_probabilidad>100){alert('Revisa el nombre y la probabilidad. Debe ser un valor mayor que 0 y máximo 100%.');return;}
  const totals=probabilityTotals(),diff=100-totals.projected;
  if(!totals.complete&&!confirm('Con este cambio las probabilidades activas sumarán '+totals.projected.toFixed(3)+'%, no 100%. Puedes guardar el ajuste, pero la ruleta no podrá publicarse hasta completar el 100%. ¿Deseas guardar de todas formas?'))return;
  if(button){button.disabled=true;button.textContent='Guardando…';}
  try{
   await rpc('ruleta_admin_guardar_premio',payload);
   // Actualización optimista: refleja la edición de inmediato mientras se confirma con el servidor.
   if(S.editPrize){
    const list=S.adminState?.premios||[],idx=list.findIndex(p=>String(p.id)===String(S.editPrize));
    if(idx>=0)list[idx]={...list[idx],nombre:payload.p_nombre,descripcion:payload.p_descripcion,tipo:payload.p_tipo,valor:payload.p_valor,probabilidad:payload.p_probabilidad,stock:payload.p_stock,beneficio_nombre:payload.p_beneficio_nombre,duracion_horas:payload.p_duracion_horas,activo:payload.p_activo};
   }
   S.editPrize=null;renderAdmin();
   try{await refreshAdmin();alert('Resultado guardado y catálogo actualizado.');}
   catch(refreshError){alert('El cambio fue guardado. Se muestra la edición local, pero no se pudo confirmar la actualización del catálogo desde el servidor. Recarga la administración para verificar.');}
  }catch(e){if(button){button.disabled=false;button.textContent='Guardar resultado';}fail(e);}
 }
 function clearPrize(){S.editPrize=null;renderAdmin();}
 function editPrize(id){S.editPrize=id;renderAdmin();const d=document.querySelectorAll('#rd-admin-root .rd-accordion');if(d[1])d[1].open=true;}
 async function saveChallenge(){try{await rpc('ruleta_admin_guardar_reto',{p_admin:S.admin,p_id:S.editChallenge,p_titulo:$('rd-c-title').value,p_descripcion:$('rd-c-desc').value,p_instrucciones:$('rd-c-instructions').value,p_puntos:Number($('rd-c-points').value||0),p_duracion_horas:Number($('rd-c-duration').value||24),p_limite_asignaciones:$('rd-c-limit').value===''?null:Number($('rd-c-limit').value),p_activo:$('rd-c-active').checked});S.editChallenge=null;alert('Reto guardado.');await refreshAdmin();}catch(e){fail(e);}}
 function clearChallenge(){S.editChallenge=null;renderAdmin();}
 function editChallenge(id){S.editChallenge=id;renderAdmin();const d=document.querySelectorAll('#rd-admin-root .rd-accordion');if(d[2])d[2].open=true;}
 async function publish(){try{await rpc('ruleta_admin_publicar',{p_admin:S.admin});alert('Jornada publicada.');await refreshAdmin();}catch(e){fail(e);}}
 async function pause(v){try{await rpc('ruleta_admin_pausar',{p_admin:S.admin,p_pausar:v,p_motivo:v?'Pausa solicitada por el administrador':null});alert(v?'Ruleta pausada.':'Ruleta reanudada.');await refreshAdmin();}catch(e){fail(e);}}
 async function resolveChallenge(id,approve){try{await rpc('ruleta_admin_reto_resolver',{p_admin:S.admin,p_reto_asignado:id,p_aprobar:approve,p_feedback:$('rd-fb-'+id)?.value||''});alert(approve?'Reto aprobado.':'Reto rechazado.');await window.refreshKingoData?.();await refreshAdmin();}catch(e){fail(e);}}
 window.ruletaUsuarioHtml=userHtml;window.ruletaUserInit=userInit;window.ruletaUserSpin=spin;window.ruletaEnviarReto=submitChallenge;
 window.ruletaAdminHtml=adminHtml;window.ruletaAdminInit=adminInit;window.ruletaGuardarConfig=saveConfig;window.ruletaGuardarPremio=savePrize;
 window.ruletaLimpiarPremio=clearPrize;window.ruletaEditarPremio=editPrize;window.ruletaGuardarReto=saveChallenge;window.ruletaLimpiarReto=clearChallenge;
 window.ruletaEditarReto=editChallenge;window.ruletaPublicar=publish;window.ruletaPausar=pause;window.ruletaResolverReto=resolveChallenge;
})();