/* KINGO · Papa Caliente. Módulo independiente. */
(function(){
 'use strict';
 const $=id=>document.getElementById(id), esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const ctx=()=>window.getSalaJuegosContext?.()||null;
 const rpc=(n,a)=>{if(typeof window.rpc!=='function')throw new Error('Conexión RPC de KINGO no disponible');return window.rpc(n,a);};
 const user=()=>{const c=ctx();if(!c?.S?.ced||!c?.S?.clave)throw new Error('Sesión KINGO no disponible');return {p_ced:c.S.ced,p_clave:c.S.clave};};
 const admin=()=>{const c=ctx();if(!c?.S?.clave)throw new Error('Clave administrativa no disponible');return {p_admin:c.S.clave};};
 let room=null,state=null,cats=[],timer=null,busy=false,adminState=null,adminEditingCategory=null,stateSignature='',audioCtx=null,lastBeepSecond=null,lastRound=null,lastGameState=null,lastEliminated=0,lastMyTurn=false,turnNoticeVisible=false;let lastClockEventId=null,pendingClockAdjustment=null,serverClockOffsetMs=0;
 try{room=localStorage.getItem('kingo-papa-caliente-room')||null}catch(e){}
 function sound(type){
  try{
   const Ctx=window.AudioContext||window.webkitAudioContext;if(!Ctx)return;
   if(!audioCtx)audioCtx=new Ctx();
   if(audioCtx.state==='suspended')audioCtx.resume();
   const now=audioCtx.currentTime;
   const tone=(freq,start,duration,wave='sine',volume=.12,endFreq=null)=>{
    const osc=audioCtx.createOscillator(),gain=audioCtx.createGain();
    osc.type=wave;osc.frequency.setValueAtTime(freq,now+start);
    if(endFreq)osc.frequency.exponentialRampToValueAtTime(Math.max(1,endFreq),now+start+duration);
    gain.gain.setValueAtTime(.0001,now+start);gain.gain.exponentialRampToValueAtTime(volume,now+start+.012);
    gain.gain.exponentialRampToValueAtTime(.0001,now+start+duration);
    osc.connect(gain);gain.connect(audioCtx.destination);osc.start(now+start);osc.stop(now+start+duration+.025);
   };
   if(type==='tick')tone(880,0,.09,'sine',.055);
   else if(type==='handoff'){tone(660,0,.12,'triangle',.11);tone(880,.11,.15,'triangle',.13);tone(1175,.25,.22,'triangle',.15);}
   else if(type==='reject'){tone(240,0,.16,'square',.09,115);tone(170,.13,.18,'square',.07,90);}
   else if(type==='boom'){
    const osc=audioCtx.createOscillator(),gain=audioCtx.createGain(),filter=audioCtx.createBiquadFilter();
    osc.type='sawtooth';osc.frequency.setValueAtTime(125,now);osc.frequency.exponentialRampToValueAtTime(32,now+.55);
    filter.type='lowpass';filter.frequency.setValueAtTime(420,now);filter.frequency.exponentialRampToValueAtTime(75,now+.55);
    gain.gain.setValueAtTime(.0001,now);gain.gain.exponentialRampToValueAtTime(.24,now+.025);gain.gain.exponentialRampToValueAtTime(.0001,now+.62);
    osc.connect(filter);filter.connect(gain);gain.connect(audioCtx.destination);osc.start(now);osc.stop(now+.65);
    tone(95,.02,.24,'triangle',.12,42);
   }else if(type==='win'){tone(523,0,.18,'triangle',.11);tone(659,.16,.18,'triangle',.11);tone(784,.32,.2,'triangle',.12);tone(1047,.52,.48,'triangle',.14);}
  }catch(e){}
 }
 function unlockSound(){try{const Ctx=window.AudioContext||window.webkitAudioContext;if(Ctx){if(!audioCtx)audioCtx=new Ctx();if(audioCtx.state==='suspended')audioCtx.resume();}}catch(e){}}
 function syncSounds(next){
  const s=next?.sala||{},ps=next?.jugadores||[],eliminated=ps.filter(p=>p.estado!=='activo').length;
  const mine=s.estado==='jugando'&&s.jugador_actual===user().p_ced;
  const eventId=Number(s.reloj_evento_id||0);
  if(lastClockEventId===null)lastClockEventId=eventId;
  else if(eventId>lastClockEventId){pendingClockAdjustment=Number(s.reloj_ajuste_segundos||0);lastClockEventId=eventId;}
  if(lastGameState==='jugando'&&eliminated>lastEliminated)sound('boom');
  if(lastGameState==='jugando'&&s.estado==='finalizada')sound('win');
  if(s.estado==='jugando'){
   if(lastRound!==null&&lastRound!==s.ronda)lastBeepSecond=null;
   lastRound=s.ronda;
   if(mine&&!lastMyTurn){turnNoticeVisible=true;sound('handoff');}
   if(!mine)turnNoticeVisible=false;
  }else{lastRound=null;lastBeepSecond=null;turnNoticeVisible=false;}
  lastMyTurn=mine;
  lastGameState=s.estado||null;lastEliminated=eliminated;
 }
 function serverNowMs(){return Date.now()+serverClockOffsetMs;}
 function showClockAdjustment(){
  if(pendingClockAdjustment===null)return;
  const node=$('pc-clock-adjustment');if(!node)return;
  const amount=pendingClockAdjustment;pendingClockAdjustment=null;
  node.textContent=(amount<0?'−':'+')+Math.abs(amount)+' s';
  node.classList.remove('pc-adjust-show');void node.offsetWidth;node.classList.add('pc-adjust-show');
  setTimeout(()=>node.classList.remove('pc-adjust-show'),1500);
 }
 function userHtml(){return '<section id="papa-caliente-root" style="margin-top:18px"><div class="card" style="background:linear-gradient(130deg,#5b2d42,#a64b43);color:#fff;border:0;padding:20px"><div class="row"><div><small>SALA DE JUEGOS · NUEVO</small><h2 style="color:#fff;margin:4px 0">🥔 Papa Caliente</h2><p style="margin:0;color:#ffe8df">¡Pasa la papa antes de que se acabe el tiempo!</p></div><span style="font-size:2.8rem">🔥</span></div></div><div id="pc-content"><div class="card">Cargando Papa Caliente…</div></div></section>';}
 function adminHtml(){return '<div id="pc-admin-root"><div class="card">Cargando configuración…</div></div>';}
 async function loadCats(){cats=await rpc('papa_caliente_categorias',user());if(!Array.isArray(cats))cats=[];}
 function lobby(){
  let checks=cats.map(c=>'<label style="display:flex;gap:8px;align-items:center;padding:8px;border:1px solid var(--line);border-radius:9px"><input type="checkbox" name="pc-cat" value="'+esc(c.clave)+'" '+(c.tipo==='oficial'?'checked':'')+' style="width:auto">'+esc(c.nombre)+'</label>').join('');
  return '<div class="card"><h3>Crear una sala</h3><p class="mute">Mínimo 2 jugadores. El máximo se configura desde administración. Comparte el código para invitar.</p><p class="mute">Configura por separado la duración global de cada ronda y el tiempo individual de respuesta. Durante una ronda, la papa puede pasar varias veces entre los jugadores activos; las participaciones no determinan las rondas.</p><label for="pc-rounds">Cantidad de rondas (1–50)</label><input id="pc-rounds" type="number" min="1" max="50" step="1" value="10" style="max-width:150px"><div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(190px,1fr));gap:12px;margin:14px 0"><div><label for="pc-round-duration">Duración de cada ronda</label><select id="pc-round-duration" style="max-width:220px"><option value="30">30 segundos</option><option value="45">45 segundos</option><option value="60" selected>1 minuto</option><option value="90">1 minuto 30 segundos</option><option value="120">2 minutos</option><option value="180">3 minutos</option><option value="240">4 minutos</option><option value="300">5 minutos</option></select><small class="mute">Es el reloj global compartido por todos los participantes.</small></div><div><label for="pc-response-duration">Tiempo de respuesta por usuario</label><select id="pc-response-duration" style="max-width:220px"><option value="5">5 segundos</option><option value="10">10 segundos</option><option value="15">15 segundos</option><option value="20" selected>20 segundos</option><option value="25">25 segundos</option><option value="30">30 segundos</option><option value="45">45 segundos</option><option value="60">60 segundos</option></select><small class="mute">Corre cada vez que un jugador recibe la papa. Nunca reinicia el reloj global.</small></div></div><small class="mute">Las participaciones no cuentan como rondas. Una ronda termina únicamente cuando se agota su reloj global; un jugador puede participar varias veces en la misma ronda.</small><b style="display:block;margin-top:12px">Categorías</b><div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:7px;margin:9px 0">'+checks+'</div><label><input id="pc-random" type="checkbox" checked style="width:auto"> Elegir categoría aleatoriamente en cada turno</label><div style="margin:12px 0;padding:12px;border:1px solid var(--line);border-radius:10px"><label for="pc-allow-repeats"><b>¿Permitir palabras repetidas durante la partida?</b></label><select id="pc-allow-repeats" style="max-width:260px"><option value="true" selected>Sí, permitir palabras repetidas</option><option value="false">No, cada palabra solo una vez</option></select><small class="mute" style="display:block;margin-top:5px">La regla aplica a toda la sala, sin importar quién haya usado la palabra o la categoría.</small></div><button onclick="papaCalienteCreate()">🥔 Crear sala</button><hr><h3>Unirse a una sala</h3><div class="row"><input id="pc-code" maxlength="6" placeholder="Código de sala" style="max-width:180px;text-transform:uppercase"><button onclick="papaCalienteJoin()">Ingresar</button></div></div>';
 }
 function avatarMarkup(p){
  const id=/^avatar_(0[1-9]|1[0-5])$/.test(String(p.avatar_id||''))?String(p.avatar_id):'avatar_01';
  const initials=String(p.nombre||'?').trim().split(/\s+/).slice(0,2).map(x=>x[0]||'').join('').toUpperCase();
  return '<img class="pc-avatar-img" src="avatars/'+id+'.svg" alt="Avatar de '+esc(p.nombre)+'" loading="lazy" onerror="this.style.display=\'none\';this.nextElementSibling.style.display=\'grid\'"><span class="pc-avatar-fallback" style="display:none">'+esc(initials||'?')+'</span>';
 }
 function roomStyles(){return '<style id="pc-room-styles">'+
 '#pc-content .pc-arena{position:relative;overflow:hidden;border-radius:24px;padding:18px 12px 24px;background:radial-gradient(ellipse at center,#fff9e9 0%,#f4e5d0 54%,#ddc4a7 100%);border:1px solid #d4b99a;box-shadow:inset 0 0 0 8px rgba(255,255,255,.28),inset 0 -18px 35px rgba(102,62,35,.12);color:#513a2d}'+
 '#pc-content .pc-arena:before{content:"";position:absolute;inset:10px;border:2px dashed rgba(124,82,51,.2);border-radius:20px;pointer-events:none}'+
 '#pc-content .pc-room-title{text-align:center;margin:0 0 8px;color:#654735;font-size:.76rem;letter-spacing:.14em;font-weight:800}'+
 '#pc-content .pc-ring{position:relative;width:min(100%,760px);height:clamp(330px,54vw,490px);margin:0 auto}'+
 '#pc-content .pc-seat{position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);width:clamp(88px,13vw,122px);min-height:112px;padding:9px 7px;border:2px solid rgba(122,86,59,.28);border-radius:18px;background:rgba(255,255,255,.92);box-shadow:0 5px 14px rgba(78,48,26,.12);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:5px;text-align:center;transition:all .2s;z-index:2}'+
 '#pc-content .pc-seat.is-current{border:3px solid #e34c28;box-shadow:0 0 0 5px rgba(227,76,40,.18),0 8px 22px rgba(119,52,25,.25);z-index:4;transform:translate(-50%,-50%) scale(1.06);background:#fff}'+
 '#pc-content .pc-seat.is-out{opacity:.48;filter:grayscale(.9)}'+
 '#pc-content .pc-avatar{width:clamp(42px,6vw,58px);height:clamp(42px,6vw,58px);border-radius:50%;overflow:hidden;display:grid;place-items:center;background:linear-gradient(145deg,#d9eee7,#9fc8bd);border:2px solid #fff;box-shadow:0 2px 7px rgba(0,0,0,.15)}'+
 '#pc-content .pc-avatar-img{width:100%;height:100%;object-fit:cover}#pc-content .pc-avatar-fallback{font-weight:900;font-size:1rem;color:#315b51}'+
 '#pc-content .pc-seat-name{font-weight:800;font-size:.82rem;line-height:1.1;max-width:100%;overflow-wrap:anywhere;color:#49372c}#pc-content .pc-seat-status{font-size:.68rem;color:#735e4d;line-height:1.1}'+
 '#pc-content .pc-potato{position:absolute;right:-8px;top:-13px;font-size:1.55rem;filter:drop-shadow(0 2px 2px rgba(0,0,0,.22));animation:pc-potato-bob 1.1s ease-in-out infinite alternate}@keyframes pc-potato-bob{to{transform:translateY(-5px) rotate(9deg)}}'+
 '#pc-content .pc-center{position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);width:clamp(132px,22vw,190px);height:clamp(132px,22vw,190px);border-radius:50%;background:radial-gradient(circle,#fff 0%,#fff8e9 60%,#e8cda9 100%);border:7px solid rgba(255,255,255,.78);box-shadow:0 7px 25px rgba(91,56,32,.2),inset 0 0 0 2px #c9a984;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;z-index:1}'+
 '#pc-content .pc-center-potato{font-size:2.5rem;line-height:1.1}#pc-content .pc-center-clock{font-size:2rem;font-weight:950;font-variant-numeric:tabular-nums;color:#b43d25;line-height:1.15}#pc-content .pc-clock-label{font-size:.65rem;font-weight:800;letter-spacing:.1em;color:#755943}#pc-content .pc-clock-adjustment{height:0;opacity:0;font-size:.9rem;font-weight:950;color:#16803c;transform:translateY(0);pointer-events:none}#pc-content .pc-clock-adjustment.pc-adjust-show{animation:pc-adjust-pop 1.45s ease-out forwards}@keyframes pc-adjust-pop{0%{opacity:0;transform:translateY(8px) scale(.8)}18%{opacity:1;transform:translateY(-2px) scale(1.12)}72%{opacity:1;transform:translateY(-8px) scale(1)}100%{opacity:0;transform:translateY(-16px) scale(.96)}}'+
 '#pc-content .pc-progress{width:76%;height:7px;background:#ead8c5;border-radius:99px;overflow:hidden;margin-top:7px}#pc-content .pc-progress>i{display:block;height:100%;background:#df633c;transition:width .2s linear}'+
 '#pc-content .pc-round-info{display:flex;justify-content:center;gap:8px;flex-wrap:wrap;margin:0 0 12px}#pc-content .pc-round-info span{background:rgba(255,255,255,.76);border:1px solid rgba(121,85,55,.2);border-radius:999px;padding:6px 12px;font-weight:800;font-size:.82rem;color:#624733}'+
 '#pc-content .pc-turn-action{margin-top:14px;border:1px solid var(--line);border-radius:16px;padding:16px;background:var(--card-bg,rgba(255,255,255,.95))}'+
 '#pc-content .pc-turn-action{width:100%;max-width:100%;min-width:0;box-sizing:border-box}'+
 '#pc-content .pc-turn-action input#pc-answer{display:block;width:100%;max-width:100%;min-width:0;min-height:54px;box-sizing:border-box;padding:12px 14px;font-size:16px;line-height:1.35;border:2px solid #b9a99b;border-radius:12px;background:#fff;color:#30251f;outline:none;transition:border-color .15s,box-shadow .15s}'+
 '#pc-content .pc-turn-action input#pc-answer:focus,#pc-content .pc-turn-action input#pc-answer.pc-answer-ready{border:2px solid #d62828;box-shadow:0 0 0 4px rgba(214,40,40,.16)}'+
 '#pc-content .pc-turn-action label{display:block;margin:10px 0 7px}'+
 '#pc-content .pc-turn-action button{max-width:100%;white-space:normal}'+
 '#pc-content .pc-word-review{margin-top:12px;padding:13px;border:2px solid #d89b48;border-radius:13px;background:#fff8e9;color:#624733}#pc-content .pc-word-review button{margin-top:8px;background:#a64035}'+
 '#pc-content .pc-turn-overlay{position:fixed;inset:0;z-index:9999;background:rgba(26,25,22,.68);display:grid;place-items:center;padding:20px;animation:pc-overlay-in .22s ease-out}#pc-content .pc-turn-popup{width:min(440px,94vw);text-align:center;background:linear-gradient(145deg,#fff9e9,#f4dfc2);border:4px solid #e34c28;border-radius:26px;padding:28px 22px;color:#55372a;box-shadow:0 18px 60px rgba(0,0,0,.4);animation:pc-popup-in .42s cubic-bezier(.2,1.4,.4,1)}#pc-content .pc-turn-popup .potato{font-size:5rem;line-height:1.15;animation:pc-popup-potato .55s ease-in-out infinite alternate}#pc-content .pc-turn-popup h2{font-size:1.8rem;margin:8px 0;color:#a83b24}#pc-content .pc-turn-popup p{margin:6px 0 16px;font-weight:700}#pc-content .pc-turn-popup button{background:#a83b24;color:#fff;padding:12px 24px;font-size:1rem}@keyframes pc-overlay-in{from{opacity:0}to{opacity:1}}@keyframes pc-popup-in{from{transform:translateY(35px) scale(.82);opacity:0}to{transform:translateY(0) scale(1);opacity:1}}@keyframes pc-popup-potato{to{transform:rotate(-12deg) scale(1.12)}}'+
 '@media(max-width:560px){#pc-content .pc-ring{height:360px}#pc-content .pc-seat{width:82px;min-height:100px;padding:6px 4px}#pc-content .pc-seat-name{font-size:.72rem}#pc-content .pc-seat-status{font-size:.62rem}#pc-content .pc-center{width:124px;height:124px}#pc-content .pc-center-clock{font-size:1.65rem}}'+
 '</style>';}
 function updateClock(){
  const s=state?.sala;if(!s?.vence_en)return;
  const remaining=Math.max(0,Math.ceil((new Date(s.vence_en).getTime()-serverNowMs())/1000));
  const clock=$('pc-clock');if(clock)clock.textContent=remaining+'s';
  const turnRemaining=s.vence_turno_en?Math.max(0,Math.ceil((new Date(s.vence_turno_en).getTime()-serverNowMs())/1000)):0;
  const turnClock=$('pc-turn-clock');if(turnClock)turnClock.textContent=turnRemaining+'s';
  if(remaining>0&&lastBeepSecond!==remaining){sound('tick');lastBeepSecond=remaining;}
  const bar=$('pc-clock-bar');if(bar){const total=Math.max(1,Number(s.duracion_ronda_segundos||s.tiempo_actual||60));bar.style.width=Math.max(0,Math.min(100,remaining/total*100))+'%';}
 }
 function render(){
  const el=$('pc-content');if(!el||!state)return;
  const s=state.sala||{},ps=state.jugadores||[],me=user().p_ced,host=s.anfitrion===me,active=ps.filter(p=>p.estado==='activo');
  if(s.estado==='lobby'){
   const mePlayer=ps.find(p=>p.cedula===me),allReady=ps.length>=2&&ps.every(p=>p.listo);
   el.innerHTML='<div class="card"><div class="row"><div><small>SALA DE ESPERA</small><h3>Código: <b style="letter-spacing:.14em">'+esc(s.codigo)+'</b></h3></div><span class="tag">'+ps.length+'/'+s.max_jugadores+' jugadores</span></div><p class="mute">Comparte el código con los participantes.</p><p class="mute">Palabras repetidas: <b>'+(s.permitir_palabras_repetidas?'Permitidas':'No permitidas')+'</b></p>'+(host?'<div style="margin:12px 0;padding:12px;border:1px solid var(--line);border-radius:12px"><b>🃏 Tarjetas especiales</b><p class="mute" style="margin:5px 0">Cada jugador recibirá hasta 3 cartas iniciales y una carta al comenzar cada ronda, si tiene espacio. Los efectos se habilitarán en una fase posterior.</p><button class="sec" onclick="papaCalienteTarjetasConfigurar('+(!state.tarjetas?.habilitadas)+')">'+(state.tarjetas?.habilitadas?'Desactivar tarjetas':'Activar tarjetas para esta partida')+'</button><small class="mute" style="display:block;margin-top:5px">'+(state.tarjetas?.habilitadas?'Activadas para esta sala.':'Desactivadas. No se repartirán cartas.')+'</small></div>':'<p class="mute">Tarjetas especiales: <b>'+(state.tarjetas?.habilitadas?'Activadas':'Desactivadas')+'</b></p>')+ps.map(p=>'<span class="tag">'+esc(p.nombre)+(p.cedula===s.anfitrion?' · Anfitrión':'')+' · '+(p.listo?'✓ Listo':'Esperando')+'</span> ').join('')+(mePlayer&&!mePlayer.listo?'<p><button onclick="papaCalienteReady(true)">✓ Estoy listo</button></p>':'')+(host?'<p><button onclick="papaCalienteStart()" '+(!allReady?'disabled':'')+'>▶ Iniciar partida</button></p>':'<p class="mute">Esperando a que todos estén listos y el anfitrión inicie…</p>')+'<button class="sec" onclick="papaCalienteLeave()">Salir</button>'+(host?'<details><summary>Crear categoría personalizada</summary><label>Nombre</label><input id="pc-cat-name"><label>Palabras aceptadas (una por línea)</label><textarea id="pc-cat-words" rows="5"></textarea><button onclick="papaCalienteCreateCategory()">Guardar categoría</button></details>':'')+'</div>';return;
  }
  if(s.estado==='finalizada'){
   el.innerHTML='<div class="card"><h3>🏆 Partida finalizada</h3><p class="mute">Podio por puntuación acumulada · premios KINGO acreditados una sola vez.</p>'+(state.resultados||[]).map(r=>'<div class="row" style="padding:9px;border-bottom:1px solid var(--line)"><b>'+(['🥇','🥈','🥉'][r.posicion-1]||r.posicion+'.')+' '+esc(r.nombre)+'</b><span><b>'+Number(r.puntuacion||0).toFixed(2)+' pts</b><small class="mute" style="display:block">Premio: '+Number(r.puntos||0)+' puntos KINGO</small></span></div>').join('')+'<button onclick="papaCalienteLeave()">Volver</button></div>';return;
  }
  const remaining=s.vence_en?Math.max(0,Math.ceil((new Date(s.vence_en).getTime()-serverNowMs())/1000)):0,holder=ps.find(p=>p.cedula===s.jugador_actual),mine=s.jugador_actual===me,accepted=state.respuesta_aceptada;
  const width=Math.max(0,Math.min(100,remaining/Math.max(1,Number(s.duracion_ronda_segundos||s.tiempo_actual)||1)*100));
  const seats=ps.map((p,i)=>{
   const angle=(-Math.PI/2)+(2*Math.PI*i/Math.max(1,ps.length)),x=50+Math.cos(angle)*42,y=50+Math.sin(angle)*39;
   const current=p.cedula===s.jugador_actual&&p.estado==='activo',out=p.estado!=='activo',status=(out?'Eliminado'+(p.posicion?' · #'+p.posicion:''):(current?'Tiene la papa':(Number(p.participaciones_ronda||0)+' participaciones')))+' · '+Number(p.puntos||0).toFixed(2)+' pts';
   return '<div class="pc-seat '+(current?'is-current ':'')+(out?'is-out':'')+'" style="left:'+x+'%;top:'+y+'%"><div class="pc-avatar">'+avatarMarkup(p)+'</div><div class="pc-seat-name">'+esc(p.nombre)+'</div><div class="pc-seat-status">'+status+'</div>'+(current?'<span class="pc-potato" aria-label="Tiene la papa">🥔</span>':'')+'</div>';
  }).join('');
  let action='';
  if(mine&&!accepted)action='<div class="pc-turn-action"><h3 style="margin-top:0">🔥 ¡Tienes la papa!</h3><div class="row"><div><small>LETRA</small><div style="font-size:2.5rem;font-weight:900">'+esc(s.letra)+'</div></div><div><small>CATEGORÍA</small><h3>'+esc(s.categoria)+'</h3></div></div><label>Escribe tu palabra</label><input id="pc-answer" maxlength="50" autocomplete="off" onpaste="return false" ondrop="return false"><small id="pc-feedback" class="mute">Se acepta con o sin tilde. Debe contener la letra '+esc(s.letra)+' en cualquier posición y pertenecer a la categoría.</small><p><b>Tiempo restante de tu participación: <span id="pc-turn-clock">--</span></b></p><small class="mute">Tienes hasta '+Number(s.tiempo_respuesta_segundos||20)+' segundos para responder y pasar la papa.</small><button onclick="papaCalienteAnswer()">Validar palabra</button>'+(Number(state.intentos_incorrectos||0)>=2?'<div style="margin-top:12px;padding:12px;border:1px solid #d89b48;border-radius:12px;background:#fff8e9;color:#624733"><b>Ya agotaste tus dos intentos de respuesta.</b><p style="margin:6px 0">Puedes pasar la papa a otro jugador activo. La selección será aleatoria.</p><button onclick="papaCalientePassRandom()">🥔 Pasar la papa</button></div>':'')+'</div>';
  else if(mine&&accepted)action='<div class="pc-turn-action"><h3 style="margin-top:0">✅ ¡Palabra aceptada! · '+Number(state.puntos_ultima_respuesta||0).toFixed(2)+' puntos</h3><p>Pasa la papa a cualquier jugador que siga activo. Puedes elegir a alguien que ya haya participado; la ronda solo termina cuando se agota el minuto.</p><p><b>Tiempo restante de tu participación: <span id="pc-turn-clock">--</span></b></p><label>¿A quién le pasas la papa?</label><select id="pc-next"><option value="">Selecciona un jugador activo</option>'+active.filter(p=>p.cedula!==me).map(p=>'<option value="'+esc(p.cedula)+'">'+esc(p.nombre)+'</option>').join('')+'</select><small class="mute">Tienes hasta '+Number(s.tiempo_respuesta_segundos||20)+' segundos desde que recibiste la papa para escribir y pasarla.</small><button onclick="papaCalientePass()">🥔 Pasar la papa</button></div>';
  else if(state.palabra_actual){const w=state.palabra_actual;action='<div class="pc-turn-action" style="text-align:center"><h3 style="margin-top:0">🥔 Palabra enviada</h3><p><b>'+esc(w.nombre)+'</b> escribió: <strong style="font-size:1.25rem">'+esc(w.palabra)+'</strong></p><p>Letra: '+esc(s.letra)+' · Categoría: '+esc(s.categoria)+'</p><div class="pc-word-review"><b>¿La palabra realmente pertenece a esta categoría?</b><p style="margin:5px 0">Votos para impugnar: '+Number(w.votos||0)+' / '+Number(w.votos_requeridos||2)+'</p>'+(w.cedula===me?'<small>Esta es tu palabra. No puedes votar por ella.</small>':(w.mi_voto?'<span class="tag">Tu voto ya fue registrado</span>':(w.puede_votar?'<button onclick="papaCalienteVoteWord()">⚖️ Votar para retirar al jugador</button>':'<small>Se necesitan al menos 3 jugadores activos para votar.</small>')))+'<small id="pc-vote-feedback" style="display:block;margin-top:7px"></small></div><p class="mute">El jugador tiene hasta '+Number(s.tiempo_respuesta_segundos||20)+' segundos para escribir y pasar la papa. El reloj de la ronda sigue corriendo por separado.</p></div>';}
  else action='<div class="pc-turn-action" style="text-align:center"><h3 style="margin-top:0">⏳ '+esc(holder?.nombre||'La sala está actualizando el turno')+'</h3><p>Está respondiendo. Cuando entregue la papa, el siguiente perfil se iluminará automáticamente.</p><b>Letra: '+esc(s.letra)+' · Categoría: '+esc(s.categoria)+'</b></div>';
  const hand=state.tarjetas?.cartas||[],availableCards=hand.filter(c=>c.estado==='disponible'),usedCards=hand.filter(c=>c.estado==='usada');
  const cardsHtml=state.tarjetas?.habilitadas?'<div class="pc-turn-action" style="margin-top:12px"><div class="row"><b>🃏 Tu mano de tarjetas</b><span class="tag">'+availableCards.length+'/3 disponibles</span></div><small class="mute">Las cartas son privadas. En esta entrega se muestran y se reparten; sus efectos se activarán después.</small><div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(155px,1fr));gap:9px;margin-top:10px">'+(availableCards.map(c=>'<div style="border:1px solid #d6bd9e;border-radius:12px;padding:10px;background:linear-gradient(145deg,#fffaf0,#f0dfc5)"><b>'+esc(c.nombre)+'</b><small style="display:block;color:#8a6042;text-transform:capitalize">'+esc(c.categoria)+'</small><small style="display:block;margin-top:5px;color:#624733">'+esc(c.descripcion)+'</small></div>').join('')||'<div class="mute">Aún no tienes cartas disponibles.</div>')+(usedCards.length?'<small class="mute" style="grid-column:1/-1">Usadas: '+usedCards.map(c=>esc(c.nombre)).join(' · ')+'</small>':'')+'</div></div>':'';
  const answerDraft=$('pc-answer')?.value??null,answerHadFocus=document.activeElement===$('pc-answer'),answerSelection=$('pc-answer')?[$('pc-answer').selectionStart,$('pc-answer').selectionEnd]:null;
  el.innerHTML=roomStyles()+'<div class="card" style="padding:12px"><div class="row"><div><small>PARTIDA EN CURSO · SALA '+esc(s.codigo)+'</small><h3 style="margin:3px 0">Ronda '+Number(s.ronda||1)+' de '+Number(s.rondas_maximas||1)+'</h3><small class="mute">Palabras repetidas: '+(s.permitir_palabras_repetidas?'Permitidas':'No permitidas')+'</small></div><span class="tag">'+active.length+' activos</span></div><div class="pc-arena"><div class="pc-room-title">🥔 SALÓN DE JUEGO · TODOS EN EL CÍRCULO</div><div class="pc-round-info"><span>LETRA: '+esc(s.letra)+'</span><span>'+esc(s.categoria)+'</span><span>'+active.length+' participantes activos</span><span>Hasta '+Number(s.tiempo_respuesta_segundos||20)+' s por participación</span></div><div class="pc-ring">'+seats+'<div class="pc-center"><div class="pc-center-potato">🥔</div><div class="pc-clock-label">RELOJ GLOBAL · '+Number(s.duracion_ronda_segundos||s.tiempo_actual||60)+' SEGUNDOS</div><div id="pc-clock" class="pc-center-clock">'+remaining+'s</div><div id="pc-clock-adjustment" class="pc-clock-adjustment" aria-live="polite"></div><div class="pc-progress"><i id="pc-clock-bar" style="width:'+width+'%"></i></div></div></div></div>'+cardsHtml+action+'</div>'+(mine&&turnNoticeVisible?'<div class="pc-turn-overlay"><div class="pc-turn-popup"><div class="potato">🥔</div><h2>¡TE TOCÓ LA PAPA!</h2><p>Es tu turno. Piensa rápido y escribe una palabra que cumpla la letra y la categoría.</p><button onclick="papaCalienteDismissNotice()">¡Vamos!</button></div></div>':'');
  const answerAfterRender=$('pc-answer');if(answerDraft!==null&&answerAfterRender){answerAfterRender.value=answerDraft;if(answerHadFocus){answerAfterRender.focus({preventScroll:true});if(answerSelection&&answerAfterRender.setSelectionRange)answerAfterRender.setSelectionRange(answerSelection[0],answerSelection[1]);}}
 }
 async function refresh(){
  if(!room||busy)return;busy=true;
  try{
   const requestStartedAt=Date.now();
   const next=await rpc('papa_caliente_estado',{...user(),p_sala:room});
   next.tarjetas=await rpc('papa_caliente_tarjetas_estado',{...user(),p_sala:room});
   const responseReceivedAt=Date.now();
   if(next?.sala?.reloj_servidor_en)serverClockOffsetMs=new Date(next.sala.reloj_servidor_en).getTime()-((requestStartedAt+responseReceivedAt)/2);
   const signatureState=next?{...next,sala:next.sala?{...next.sala}:next.sala}:next;
   if(signatureState?.sala)delete signatureState.sala.reloj_servidor_en;
   const signature=JSON.stringify(signatureState);
   if(signature!==stateSignature){syncSounds(next);state=next;stateSignature=signature;render();showClockAdjustment();}

  }
  catch(e){if(/acceso|sala/i.test(String(e.message||''))){room=null;state=null;stateSignature='';try{localStorage.removeItem('kingo-papa-caliente-room')}catch(x){}await loadCats();$('pc-content').innerHTML=lobby();}else{const el=$('pc-content');if(el)el.innerHTML='<div class="card err">'+esc(e.message)+'</div>';}}
  finally{busy=false;}
 }
 async function init(){
  if(!$('papa-caliente-root'))return;
  stateSignature='';
  try{if(room)await refresh();else{await loadCats();$('pc-content').innerHTML=lobby();}
   if(timer)clearInterval(timer);let uiTicks=0;timer=setInterval(()=>{if(room){updateClock();if(++uiTicks%4===0)refresh();}},250);
  }catch(e){const el=$('pc-content');if(el)el.innerHTML='<div class="card err">'+esc(e.message)+'</div>';}
 }
 async function create(){unlockSound();try{const selected=[...document.querySelectorAll('[name="pc-cat"]:checked')].map(x=>x.value);if(!selected.length)throw new Error('Selecciona al menos una categoría.');const roundSeconds=Number($('pc-round-duration')?.value||60),responseSeconds=Number($('pc-response-duration')?.value||20);if(!Number.isInteger(roundSeconds)||roundSeconds<30||roundSeconds>300)throw new Error('La ronda debe durar entre 30 y 300 segundos.');if(!Number.isInteger(responseSeconds)||responseSeconds<5||responseSeconds>60)throw new Error('El tiempo de respuesta debe estar entre 5 y 60 segundos.');const r=await rpc('papa_caliente_crear_sala',{...user(),p_categorias:selected,p_aleatoria:!!$('pc-random')?.checked,p_rondas:(()=>{const n=Number($('pc-rounds')?.value||10);if(!Number.isInteger(n)||n<1||n>50)throw new Error('Configura entre 1 y 50 rondas.');return n;})(),p_duracion_ronda_segundos:Number($('pc-round-duration')?.value||60),p_tiempo_respuesta_segundos:Number($('pc-response-duration')?.value||20),p_permitir_palabras_repetidas:$('pc-allow-repeats')?.value!=='false'});room=r.id;localStorage.setItem('kingo-papa-caliente-room',room);await refresh();}catch(e){alert(e.message);}}
 async function join(){unlockSound();try{const code=$('pc-code')?.value.trim().toUpperCase();if(!code||code.length!==6)throw new Error('Escribe el código de seis caracteres.');const r=await rpc('papa_caliente_unirse_sala',{...user(),p_codigo:code});room=r.id;localStorage.setItem('kingo-papa-caliente-room',room);await refresh();}catch(e){alert(e.message);}}
 async function ready(value){unlockSound();try{await rpc('papa_caliente_listo',{...user(),p_sala:room,p_listo:!!value});stateSignature='';await refresh();}catch(e){alert(e.message);}}
 async function start(){unlockSound();try{await rpc('papa_caliente_iniciar',{...user(),p_sala:room});await refresh();}catch(e){alert(e.message);}}
 async function configureCards(enabled){unlockSound();try{await rpc('papa_caliente_tarjetas_configurar',{...user(),p_sala:room,p_habilitadas:!!enabled});stateSignature='';await refresh();}catch(e){alert(e.message);}}
 async function answer(){unlockSound();const input=$('pc-answer');if(input){input.classList.add('pc-answer-ready');input.focus();}try{const r=await rpc('papa_caliente_responder',{...user(),p_sala:room,p_palabra:input?.value||''});const msg=r.valida?('¡Correcto! '+Number(r.puntos||0).toFixed(2)+' puntos por responder en '+(Number(r.tiempo_ms||0)/1000).toFixed(2)+' segundos.'):r.mensaje||'Respuesta procesada.';if(!r.valida&&!r.expirado)sound('reject');await refresh();const fb=$('pc-feedback');if(fb)fb.textContent=msg+(!r.valida&&!r.expirado?' Intentos incorrectos: '+Number(r.intentos_incorrectos||0)+'/2.':'');}catch(e){sound('reject');const fb=$('pc-feedback');if(fb)fb.textContent=e.message;}}
 async function pass(){unlockSound();try{const target=$('pc-next')?.value;if(!target)throw new Error('Selecciona a cualquier jugador activo para pasar la papa.');await rpc('papa_caliente_pasarpapa',{...user(),p_sala:room,p_destino:target});await refresh();}catch(e){alert(e.message);}}
 async function passRandom(){unlockSound();try{if(Number(state?.intentos_incorrectos||0)<2)throw new Error('Necesitas dos intentos incorrectos para pasar la papa de forma aleatoria.');const r=await rpc('papa_caliente_pasarpapa',{...user(),p_sala:room,p_destino:null});if(r?.pasado===false){const fb=$('pc-feedback');if(fb)fb.textContent=r.mensaje||'No hay otro participante activo al cual pasar la papa.';return;}await refresh();}catch(e){await refresh();const fb=$('pc-feedback');if(fb)fb.textContent=e.message;}}
 async function voteWord(){unlockSound();const fb=$('pc-vote-feedback');try{const r=await rpc('papa_caliente_votar_palabra',{...user(),p_sala:room});if(fb)fb.textContent=r.mensaje||'Voto registrado.';await refresh();}catch(e){if(fb)fb.textContent=e.message;else alert(e.message);}}
 async function createCategory(){try{const words=String($('pc-cat-words')?.value||'').split(/\r?\n/).map(x=>x.trim()).filter(Boolean);await rpc('papa_caliente_categoria_crear',{...user(),p_sala:room,p_nombre:$('pc-cat-name')?.value.trim(),p_palabras:words});await loadCats();await refresh();alert('Categoría personalizada guardada.');}catch(e){alert(e.message);}}
 async function leave(){unlockSound();try{if(room&&state?.sala?.estado==='lobby')await rpc('papa_caliente_salir_sala',{...user(),p_sala:room});}catch(e){alert(e.message);return;}room=null;state=null;stateSignature='';try{localStorage.removeItem('kingo-papa-caliente-room')}catch(e){}init();}
 async function adminInit(){const el=$('pc-admin-root');if(!el)return;try{adminState=await rpc('papa_caliente_admin_estado',admin());renderAdmin();}catch(e){el.innerHTML='<div class="card err">'+esc(e.message)+'</div>';}}
 function renderAdmin(){
  const el=$('pc-admin-root');if(!el||!adminState)return;
  const lex=adminState.lexico||{};
  const cats=(adminState.categorias||[]).map(c=>'<div style="padding:12px 0;border-bottom:1px solid var(--line)"><div class="row"><div><b>'+esc(c.nombre)+'</b><small class="mute" style="display:block">'+(c.tipo==='oficial'?'Oficial':'Personalizada')+' · '+Number(c.palabras||0)+' palabras KINGO · '+(c.activa?'Activa':'Inactiva')+'</small></div><div class="row"><button class="sec" onclick="papaCalienteAdminEditCategory(\''+esc(c.clave)+'\')">Editar</button><button class="sec" onclick="papaCalienteAdminCategoryStatus(\''+esc(c.clave)+'\','+(!c.activa)+')">'+(c.activa?'Eliminar':'Reactivar')+'</button></div></div>'+(adminEditingCategory===c.clave?'<div style="margin-top:10px;padding:12px;border-radius:10px;background:var(--surface,rgba(0,0,0,.035))"><label>Nombre de la categoría</label><input id="pc-edit-cat-name" value="'+esc(c.nombre)+'" maxlength="50"><label>Reemplazar palabras propias (una por línea)</label><textarea id="pc-edit-cat-words" rows="6" placeholder="Deja vacío para conservar las palabras actuales"></textarea><small class="mute">Si agregas palabras, reemplazaremos el banco manual de esta categoría. El diccionario general de español no se elimina.</small><div class="row"><button onclick="papaCalienteAdminUpdateCategory(\''+esc(c.clave)+'\')">Guardar cambios</button><button class="sec" onclick="papaCalienteAdminCancelEdit()">Cancelar</button></div></div>':'')+'</div>').join('');
  el.innerHTML='<div class="card"><h3>Configuración de Papa Caliente</h3><p class="mute">El máximo se aplica a salas nuevas. Las salas existentes conservan su configuración.</p><label>Máximo de jugadores por sala (2–100)</label><input id="pc-admin-max" type="number" min="2" value="'+Number(adminState.max_jugadores||10)+'"><p class="mute"><b>Duración fija de cada ronda: 60 segundos.</b> Cada participación tiene hasta 20 segundos para responder y pasar la papa.</p><label>Premios KINGO para 1.º, 2.º y 3.º, separados por coma</label><input id="pc-admin-prizes" value="'+(adminState.premios||[100,50,25]).join(',')+'"><label>Puntos máximos por palabra válida</label><input id="pc-admin-max-points" type="number" min="1" max="1000" value="'+Number(adminState.puntos_maximos_respuesta||10)+'"><small class="mute">La puntuación disminuye proporcionalmente segundo a segundo y llega a cero al agotarse el tiempo.</small><button onclick="papaCalienteAdminSave()">Guardar configuración</button></div><div class="card"><h3>Diccionario inteligente</h3><p class="mute">Prioridad: banco KINGO y después copia local sincronizada de Wikcionario español. Las partidas no consultan internet.</p><div class="row"><b>Fuente: Wikcionario español</b><span class="tag">'+(lex.palabras?Number(lex.palabras).toLocaleString('es-CO')+' palabras':'Pendiente de carga')+'</span></div><p class="mute">Versión: '+esc(lex.version||'Sin sincronizar')+' · Última sincronización: '+esc(lex.sincronizado_en?new Date(lex.sincronizado_en).toLocaleString('es-CO'):'Nunca')+'</p><label>Versión o fecha del archivo importado</label><input id="pc-lex-version" placeholder="ej. wikcionario-es-2026-12"><label>Archivo JSONL preparado (una línea por palabra: palabra y etiquetas)</label><input id="pc-lex-file" type="file" accept=".jsonl,.json,.txt,application/json"><button onclick="papaCalienteAdminImportLexicon()">Importar / sincronizar copia local</button><small id="pc-lex-feedback" class="mute">La importación se procesa en lotes de 5.000 entradas.</small><p class="mute">Formato por línea: {"palabra":"mariposa","etiquetas":["animales","insectos"]}. Se deben conservar los avisos de atribución y licencia del conjunto de Wikcionario.</p></div><div class="card"><h3>Administrar categorías</h3><p class="mute">Edita nombres y palabras, o elimina una categoría de las nuevas partidas. Eliminar la desactiva y conserva las partidas y registros anteriores.</p>'+cats+'</div><div class="card"><h3>Crear categoría</h3><p class="mute">Agrega una categoría personalizada y su banco inicial de palabras.</p><label>Nombre de categoría</label><input id="pc-admin-cat-name"><label>Palabras aceptadas (una por línea)</label><textarea id="pc-admin-cat-words" rows="7"></textarea><button onclick="papaCalienteAdminCategorySave()">Guardar categoría y diccionario</button></div>';
 }
 async function adminSave(){try{const times=[60],prizes=$('pc-admin-prizes').value.split(',').map(x=>Number(x.trim()));await rpc('papa_caliente_admin_guardar_v2',{...admin(),p_max:Number($('pc-admin-max').value),p_tiempos:times,p_premios:prizes,p_puntos_maximos:Number($('pc-admin-max-points').value)});await adminInit();alert('Configuración guardada.');}catch(e){alert(e.message);}}
 async function adminCategorySave(){try{const words=String($('pc-admin-cat-words').value||'').split(/\r?\n/).map(x=>x.trim()).filter(Boolean);await rpc('papa_caliente_admin_categoria_guardar',{...admin(),p_nombre:$('pc-admin-cat-name').value.trim(),p_palabras:words});await adminInit();alert('Categoría y diccionario guardados.');}catch(e){alert(e.message);}}
 async function adminEditCategory(key){adminEditingCategory=key;renderAdmin();}
 function adminCancelEdit(){adminEditingCategory=null;renderAdmin();}
 async function adminUpdateCategory(key){try{const name=String($('pc-edit-cat-name')?.value||'').trim();const raw=String($('pc-edit-cat-words')?.value||'').trim();const words=raw?raw.split(String.fromCharCode(10)).map(x=>x.trim()).filter(Boolean):null;await rpc('papa_caliente_admin_categoria_actualizar',{...admin(),p_clave:key,p_nombre:name,p_palabras:words});adminEditingCategory=null;await adminInit();alert('Categoría actualizada correctamente.');}catch(e){alert(e.message);}}
 async function adminCategoryStatus(key,active){const action=active?'reactivar':'eliminar';if(!confirm('¿Deseas '+action+' esta categoría? '+(active?'Volverá a aparecer para nuevas partidas.':'Se ocultará para nuevas partidas; las salas y registros anteriores se conservarán.')))return;try{await rpc('papa_caliente_admin_categoria_estado',{...admin(),p_clave:key,p_activa:!!active});adminEditingCategory=null;await adminInit();alert(active?'Categoría reactivada.':'Categoría eliminada de las nuevas partidas.');}catch(e){alert(e.message);}}
 async function adminTagsSave(key){try{const raw=$('pc-tags-'+key)?.value||'';const tags=raw.split(',').map(x=>x.trim().toLowerCase()).filter(Boolean);await rpc('papa_caliente_admin_etiquetas_guardar',{...admin(),p_categoria:key,p_etiquetas:tags});await adminInit();alert('Etiquetas temáticas guardadas.');}catch(e){alert(e.message);}}
 async function adminImportLexicon(){
  const input=$('pc-lex-file'),feedback=$('pc-lex-feedback'),version=String($('pc-lex-version')?.value||'').trim();
  if(!input?.files?.[0]){if(feedback)feedback.textContent='Selecciona primero un archivo JSONL.';return;}
  if(!version){if(feedback)feedback.textContent='Indica la versión del diccionario para identificar la sincronización.';return;}
  try{
   const file=input.files[0],reader=file.stream().getReader(),decoder=new TextDecoder();
   let pending='',batch=[],total=0,lineNo=0;
   const sendBatch=async()=>{
    if(!batch.length)return;
    await rpc('papa_caliente_admin_importar_lexico',{...admin(),p_items:batch,p_version:version,p_final:false});
    total+=batch.length;batch=[];
    if(feedback)feedback.textContent='Importadas '+total.toLocaleString('es-CO')+' palabras…';
   };
   const consume=async(line)=>{
    if(!line.trim())return;
    lineNo++;
    let x;try{x=JSON.parse(line)}catch(e){throw new Error('JSON inválido en la línea '+lineNo);}
    const word=String(x.palabra||x.word||'').trim();
    const tags=Array.isArray(x.etiquetas)?x.etiquetas:[];
    if(word.length>=2&&word.length<=50)batch.push({palabra:word,etiquetas:tags.map(v=>String(v).toLowerCase().trim()).filter(Boolean)});
    if(batch.length>=5000)await sendBatch();
   };
   while(true){
    const part=await reader.read();if(part.done)break;
    pending+=decoder.decode(part.value,{stream:true});
    const lines=pending.split(/\r?\n/);pending=lines.pop()||'';
    for(const line of lines)await consume(line);
   }
   pending+=decoder.decode();if(pending.trim())await consume(pending);
   await sendBatch();
   if(!total)throw new Error('El archivo no contiene palabras válidas.');
   await rpc('papa_caliente_admin_importar_lexico',{...admin(),p_items:[],p_version:version,p_final:true});
   await adminInit();if(feedback)feedback.textContent='Sincronización completada: '+total.toLocaleString('es-CO')+' palabras procesadas.';
  }catch(e){if(feedback)feedback.textContent='No se pudo importar: '+e.message;}
 }
 window.papaCalienteHtml=userHtml;window.papaCalienteAdminHtml=adminHtml;window.papaCalienteInit=init;window.papaCalienteAdminInit=adminInit;
 window.papaCalienteCreate=create;window.papaCalienteJoin=join;window.papaCalienteReady=ready;window.papaCalienteStart=start;window.papaCalienteTarjetasConfigurar=configureCards;window.papaCalienteAnswer=answer;window.papaCalientePass=pass;window.papaCalientePassRandom=passRandom;window.papaCalienteVoteWord=voteWord;window.papaCalienteDismissNotice=()=>{turnNoticeVisible=false;document.querySelector('#pc-content .pc-turn-overlay')?.remove();};window.papaCalienteLeave=leave;window.papaCalienteCreateCategory=createCategory;window.papaCalienteAdminSave=adminSave;window.papaCalienteAdminCategorySave=adminCategorySave;window.papaCalienteAdminEditCategory=adminEditCategory;window.papaCalienteAdminCancelEdit=adminCancelEdit;window.papaCalienteAdminUpdateCategory=adminUpdateCategory;window.papaCalienteAdminCategoryStatus=adminCategoryStatus;window.papaCalienteAdminTags=adminTagsSave;window.papaCalienteAdminImportLexicon=adminImportLexicon;
 window.papaCalienteCleanup=()=>{if(timer)clearInterval(timer);timer=null;lastBeepSecond=null;};
 document.addEventListener('visibilitychange',()=>{if(!document.hidden&&room&&$('papa-caliente-root'))refresh();});
})();