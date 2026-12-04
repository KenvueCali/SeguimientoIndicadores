/* Modo duelo Flappy Bird: invitaciones privadas y carrera sincronizada. */
(function(){
 const $=id=>document.getElementById(id), esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 let timer=null,channel=null,room=null,contacts=[],ctx=null,game=null,raf=0,lastSend=0;
 const get=()=>window.getSalaJuegosContext?.()||null;
 const rpc=(fn,args)=>window.rpc(fn,args);
 function panel(){
  return `<section class="card" id="sj-duel-panel" style="border:1px solid #9cc7d0">
   <div class="row"><div><b>⚔️ Duelo multijugador</b><div class="mute">Invita a un compañero y compitan en el mismo recorrido.</div></div><span class="tag">2 jugadores · tiempo real</span></div>
   <div id="sj-duel-content"><p class="mute">Cargando jugadores e invitaciones…</p></div>
  </section>`;
 }
 function render(){
  const el=$('sj-duel-content');if(!el)return;
  const invites=window.__sjDuelState?.invitaciones||[],active=window.__sjDuelState?.activas||[];
  if(game){el.innerHTML=gameHtml();bindCanvas();return;}
  let html='<div class="row" style="align-items:flex-end;gap:10px;flex-wrap:wrap"><div style="flex:1;min-width:190px"><label for="sj-duel-contact">Invitar a un compañero</label><select id="sj-duel-contact"><option value="">Selecciona un usuario</option>'+contacts.map(x=>'<option value="'+esc(x.cedula)+'">'+esc(x.nombre)+'</option>').join('')+'</select></div><button id="sj-duel-invite">Enviar invitación</button></div>';
  if(invites.length)html+='<div style="margin-top:12px"><b>📩 Invitaciones recibidas</b>'+invites.map(x=>'<div class="row" style="padding:8px 0;border-top:1px solid var(--line)"><span>'+esc(x.creador)+' te invita a jugar</span><span class="row"><button data-accept="'+x.id+'">Aceptar</button><button class="sec" data-reject="'+x.id+'">Rechazar</button></span></div>').join('')+'</div>';
  if(active.length)html+='<div style="margin-top:12px"><b>🎮 Partida disponible</b>'+active.map(x=>'<div class="row"><span>'+esc(x.creador)+' vs. '+esc(x.invitado)+'</span><button data-open="'+x.id+'">Entrar a la partida</button></div>').join('')+'</div>';
  if(!invites.length&&!active.length)html+='<p class="mute" style="margin:10px 0 0">No tienes invitaciones pendientes ni partidas activas.</p>';
  el.innerHTML=html;
  $('sj-duel-invite')?.addEventListener('click',invite);
  el.querySelectorAll('[data-accept]').forEach(b=>b.onclick=()=>respond(b.dataset.accept,true));
  el.querySelectorAll('[data-reject]').forEach(b=>b.onclick=()=>respond(b.dataset.reject,false));
  el.querySelectorAll('[data-open]').forEach(b=>b.onclick=()=>openRoom(b.dataset.open));
 }
 function gameHtml(){
  return '<div class="row"><div><b>'+esc(room.opponent||'Compañero')+'</b><div class="mute">Ambos pájaros comparten tubos y velocidad.</div></div><span class="tag">Velocidad progresiva</span></div>'+
  '<div style="position:relative;background:#bdeaf0;border-radius:12px;overflow:hidden;margin-top:10px"><canvas id="sj-duel-canvas" width="720" height="420" style="display:block;width:100%;height:auto;touch-action:manipulation"></canvas></div>'+
  '<div class="row" style="margin-top:10px"><span id="sj-duel-status" class="mute">Esperando el inicio…</span><button id="sj-duel-flap">⬆ Volar</button></div><p class="mute">Controles: clic en el juego, botón Volar o tecla S. Al caer un pájaro, el otro puede continuar.</p>';
 }
 async function refresh(){
  ctx=get();if(!ctx?.S?.ced)return;
  try{window.__sjDuelState=await rpc('sala_juegos_duelos_estado',{p_ced:ctx.S.ced,p_clave:ctx.S.clave});if(!game)render();}
  catch(e){const el=$('sj-duel-content');if(el)el.textContent='No se pudo consultar el modo multijugador: '+e.message;}
 }
 async function load(){
  ctx=get();if(!ctx?.S?.ced||ctx.S.a)return;
  try{contacts=await rpc('sala_juegos_duelos_contactos',{p_ced:ctx.S.ced,p_clave:ctx.S.clave})||[];}catch(e){contacts=[];}
  await refresh();
  if(timer)clearInterval(timer);timer=setInterval(refresh,4000);
 }
 async function invite(){
  const target=$('sj-duel-contact')?.value;if(!target){alert('Selecciona a un compañero.');return;}
  try{await rpc('sala_juegos_duelos_crear',{p_ced:ctx.S.ced,p_clave:ctx.S.clave,p_invitado:target});await refresh();alert('Invitación enviada. Tu compañero tiene 5 minutos para responder.');}
  catch(e){alert(e.message);}
 }
 async function respond(id,yes){
  try{await rpc('sala_juegos_duelos_responder',{p_ced:ctx.S.ced,p_clave:ctx.S.clave,p_id:id,p_aceptar:yes});await refresh();}
  catch(e){alert(e.message);}
 }
 async function openRoom(id){
  await refresh();const all=window.__sjDuelState?.activas||[];const r=all.find(x=>x.id===id);if(!r)return;
  const me=String(ctx.S.ced),host=String(r.creador_cedula)===me;
  room={...r,host,opponent:host?r.invitado:r.creador};game={status:'waiting',players:[{name:r.creador,y:185,vy:0,score:0,alive:true,color:'#f4bd35'},{name:r.invitado,y:245,vy:0,score:0,alive:true,color:'#36a9d6'}],pipes:[],elapsed:0,frame:0,last:0,started:false,ended:false};
  const el=$('sj-duel-content');if(el)el.innerHTML=gameHtml();
  await connectRoom();bindCanvas();
  setStatus(room.host?'Esperando a que el otro jugador entre…':'Conectado. Esperando al anfitrión…');
  if(room.host&&Object.keys(channel?.presenceState?.()||{}).length>=2)startHost();
 }
 async function connectRoom(){
  if(channel){try{await channel.unsubscribe();}catch(e){}}
  channel=window.__sjDuelSupabaseChannel?.(room.id)||null;
  if(!channel){
   // Reutiliza el cliente Supabase de la aplicación a través del canal global.
   channel=window.supabaseClient?.channel?.('flappy-duel-'+room.id,{config:{presence:{key:String(ctx.S.ced)}}})||null;
  }
  if(!channel){setStatus('No se pudo abrir el canal en tiempo real.');return;}
  channel.on('presence',{event:'sync'},()=>{if(room.host&&Object.keys(channel.presenceState()||{}).length>=2&&game&&!game.started)startHost();});
  channel.on('broadcast',{event:'snapshot'},({payload})=>{if(!room.host&&payload)drawRemote(payload);});
  channel.on('broadcast',{event:'flap'},({payload})=>{if(room.host&&payload){const i=Number(payload.player);if(i>=0&&i<2&&game.players[i].alive)game.players[i].vy=-7.2;}});
  await channel.subscribe();
  await channel.track({cedula:String(ctx.S.ced),joined_at:new Date().toISOString()});
 }
 function send(event,payload){try{channel?.send({type:'broadcast',event,payload});}catch(e){}}
 function setStatus(t){const e=$('sj-duel-status');if(e)e.textContent=t;}
 function bindCanvas(){
  const c=$('sj-duel-canvas');if(!c)return;
  const flap=()=>{if(!game||game.ended)return;const i=room.host?0:1;if(room.host){if(game.started&&game.players[i].alive)game.players[i].vy=-7.2;}else send('flap',{player:1});};
  c.onpointerdown=e=>{e.preventDefault();flap();};$('sj-duel-flap').onclick=flap;
  document.onkeydown=e=>{if(String(e.key).toLowerCase()==='s'&&!e.repeat&&!/INPUT|TEXTAREA|SELECT/.test(e.target?.tagName||'')){e.preventDefault();flap();}};
  drawScene(game);
 }
 function startHost(){
  game.started=true;game.last=0;game.startedAt=performance.now();setStatus('¡Ya! Sobrevive y supera a tu compañero.');send('snapshot',serialize());cancelAnimationFrame(raf);raf=requestAnimationFrame(tick);
 }
 function serialize(){return {players:game.players.map(p=>({name:p.name,y:p.y,score:p.score,alive:p.alive,color:p.color})),pipes:game.pipes.map(p=>({...p})),elapsed:game.elapsed,started:game.started,ended:game.ended};}
 function drawRemote(s){if(!game||room.host)return;game.players=s.players;game.pipes=s.pipes;game.elapsed=s.elapsed;game.started=s.started;game.ended=s.ended;drawScene(game);if(s.ended)setStatus(s.winner||'Partida finalizada');else setStatus('Partida en curso · '+Math.floor(s.elapsed)+' s');}
 function tick(ts){
  if(!game||!room?.host||game.ended)return;
  const dt=game.last?Math.min((ts-game.last)/16.667,2):1;game.last=ts;game.elapsed=(ts-game.startedAt)/1000;
  const speed=2.7+Math.min(game.elapsed/90,.6)*2.7,gap=Math.max(112,158-Math.min(game.elapsed/90,1)*28);
  game.frame+=dt;
  if(!game.pipes.length||game.pipes[game.pipes.length-1].x<480)game.pipes.push({x:730,top:60+Math.random()*145,gap,passed:[false,false]});
  game.pipes.forEach(p=>p.x-=speed*dt);game.pipes=game.pipes.filter(p=>p.x>-90);
  game.players.forEach((p,i)=>{if(!p.alive)return;p.vy+=.38*dt;p.y+=p.vy*dt;if(p.y<10||p.y>372)p.alive=false;
   game.pipes.forEach(pipe=>{if(!pipe.passed[i]&&pipe.x+70<180){pipe.passed[i]=true;p.score++;}if(180+13>pipe.x+24&&180-13<pipe.x+66&&(p.y-13<pipe.top||p.y+13>pipe.top+pipe.gap))p.alive=false;});
  });
  drawScene(game);
  if(ts-lastSend>55){send('snapshot',serialize());lastSend=ts;}
  if(game.players.every(p=>!p.alive)){finishHost();return;}
  raf=requestAnimationFrame(tick);
 }
 function drawScene(g){
  const c=$('sj-duel-canvas');if(!c)return;const x=c.getContext('2d');x.clearRect(0,0,720,420);x.fillStyle='#bdeaf0';x.fillRect(0,0,720,420);
  x.fillStyle='#e7f8f7';for(let i=0;i<4;i++){x.beginPath();x.arc((i*205-g.frame*.4+820)%820,85+(i%2)*45,26,0,7);x.arc((i*205-g.frame*.4+850)%820,82+(i%2)*45,30,0,7);x.fill();}
  x.fillStyle='#269b59';g.pipes.forEach(p=>{x.fillRect(p.x,0,66,p.top-18);x.fillRect(p.x-7,p.top-18,80,18);x.fillRect(p.x-7,p.top+p.gap,80,18);x.fillRect(p.x,p.top+p.gap+18,66,420-p.top-p.gap-18);});
  x.fillStyle='#d8c17c';x.fillRect(0,380,720,40);
  g.players.forEach((p,i)=>{if(!p.alive){x.globalAlpha=.3;}x.fillStyle=p.color;x.beginPath();x.ellipse(180,p.y,19,15,0,0,Math.PI*2);x.fill();x.fillStyle='#fff';x.beginPath();x.arc(187,p.y-6,4,0,7);x.fill();x.fillStyle='#17384a';x.beginPath();x.arc(188,p.y-6,2,0,7);x.fill();x.globalAlpha=1;x.fillStyle=p.color;x.font='bold 16px system-ui';x.textAlign='left';x.fillText((i===0?'1 · ':'2 · ')+p.name+'  '+p.score,16,25+i*25);});
  x.textAlign='center';x.fillStyle='#17384a';x.font='bold 38px system-ui';x.fillText(Math.floor(g.elapsed||0)+'s',360,65);
 }
 async function finishHost(){
  if(game.ended)return;game.ended=true;cancelAnimationFrame(raf);
  const a=game.players[0],b=game.players[1],winner=a.score===b.score?null:a.score>b.score?room.creador_cedula:room.invitado_cedula;
  const result={creador_puntaje:a.score,invitado_puntaje:b.score,ganador_cedula:winner};
  try{await rpc('sala_juegos_duelos_finalizar',{p_ced:ctx.S.ced,p_clave:ctx.S.clave,p_id:room.id,p_resultado:result});}catch(e){}
  send('snapshot',{...serialize(),winner:winner===null?'Empate':winner===room.creador_cedula?a.name+' ganó':b.name+' ganó'});
  setStatus(winner===null?'¡Empate!':winner===room.creador_cedula?'¡Ganó '+a.name+'!':'¡Ganó '+b.name+'!');
  const el=$('sj-duel-content');if(el)el.insertAdjacentHTML('beforeend','<p><b>Resultado independiente:</b> '+a.score+' vs. '+b.score+'. No modifica récords, niveles ni puntos personales.</p><button class="sec" id="sj-duel-back">Volver a invitaciones</button>');$('sj-duel-back')?.addEventListener('click',()=>{game=null;room=null;refresh();});
 }
 const originalHtml=window.salaJuegosHtml;
 if(originalHtml)window.salaJuegosHtml=function(){return originalHtml().replace('<div class="stats">',panel()+'<div class="stats">');};
 const originalInit=window.salaJuegosInit;
 if(originalInit)window.salaJuegosInit=async function(){await originalInit();await load();};
 window.addEventListener('beforeunload',()=>{if(timer)clearInterval(timer);if(channel)channel.unsubscribe();});
})();