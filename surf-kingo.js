/* Surf KINGO · juego arcade individual con física ligera y recompensas verificadas por Supabase. */
(function(){
  'use strict';
  const $=id=>document.getElementById(id);
  const esc=s=>String(s==null?'':s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const ctx=()=>window.getSalaJuegosContext?.();
  const rpc=(name,args)=>window.rpc(name,args);
  let userState=null,adminState=null,game=null,raf=0,canvas=null,gctx=null,keys={},handlers=null,lastFrame=0;
  let userCedula=null,finishing=false;
  function userHtml(){
    return '<section class="card" id="surf-kingo-root" style="padding:0;overflow:hidden;border:1px solid #c5dce8">'+
      '<div style="padding:22px;background:linear-gradient(125deg,#075985,#0e8f83 65%,#e0a526);color:#fff">'+
        '<div class="row" style="align-items:center"><div><div style="font-size:.78rem;letter-spacing:.13em;font-weight:800;opacity:.85">SALA DE JUEGOS · JUEGO 07</div><h2 style="font-size:2rem;color:#fff;margin:5px 0">🌊 Surf KINGO</h2><p style="margin:0;color:#e4fbff">Domina las olas, encadena maniobras y supera tu récord.</p></div><div style="font-size:3.5rem">🏄</div></div>'+
      '</div>'+
      '<div class="stats" style="padding:12px 14px 0">'+
        '<div><b id="surf-best">0</b><span>Mi récord</span></div><div><b id="surf-last">0</b><span>Última partida</span></div><div><b id="surf-points">0</b><span>Puntos hoy</span></div><div><b id="surf-runs">0</b><span>Partidas hoy</span></div>'+
      '</div>'+
      '<div style="padding:14px">'+
        '<div class="row" style="margin-bottom:8px"><div><b id="surf-status">Prepara tu tabla</b><div class="mute" id="surf-hint">Esquiva boyas, mantén el equilibrio y aprovecha las olas.</div></div><span class="tag" id="surf-time-tag">120 segundos</span></div>'+
        '<div style="position:relative;background:#d8f4fa;border-radius:14px;overflow:hidden;border:1px solid #b7dce7">'+
          '<canvas id="surf-canvas" width="960" height="540" aria-label="Juego Surf KINGO" style="display:block;width:100%;height:auto;touch-action:none"></canvas>'+
          '<div id="surf-overlay" style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;background:rgba(7,35,55,.24);padding:18px">'+
            '<div style="max-width:420px;background:rgba(255,255,255,.96);color:#12334a;padding:22px;border-radius:16px;text-align:center;box-shadow:0 12px 34px rgba(0,0,0,.2)">'+
              '<div style="font-size:3rem">🏄‍♂️</div><h3 style="margin:4px 0 8px">¿Listo para surfear?</h3><p class="mute">Muévete para equilibrar la tabla y salta para esquivar obstáculos. Cada aterrizaje limpio puede sumar una maniobra.</p>'+
              '<button type="button" id="surf-start">▶ Comenzar a surfear</button><p id="surf-overlay-note" class="mute" style="margin:10px 0 0"></p>'+
            '</div>'+
          '</div>'+
        '</div>'+
        '<div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap"><span class="tag">← → / A D · Equilibrio</span><span class="tag">↓ / S · Estabilizar</span><span class="tag">↑ / W / Espacio · Saltar</span><span class="tag">Mouse · Inclinar</span><span class="tag">Clic · Saltar</span></div>'+
        '<div class="row" style="margin-top:10px"><div style="flex:1"><div class="mute">Equilibrio</div><div style="height:10px;background:#d9e6ed;border-radius:9px;overflow:hidden"><div id="surf-balance" style="height:100%;width:100%;background:#0e8f83;transition:width .1s"></div></div></div><div style="text-align:right;min-width:130px"><div class="mute">Puntuación actual</div><b id="surf-live-score" style="font-size:1.35rem">0</b></div></div>'+
      '</div>'+
      '<div class="card" style="margin:0 14px 14px"><div class="row"><b>🏆 Ranking diario de surf</b><span class="tag">Mejor partida por persona</span></div><div id="surf-ranking" class="mute" style="margin-top:8px">Aún no hay resultados hoy.</div></div>'+
      '<p class="mute" style="padding:0 16px 14px;margin:0;font-size:.82rem">La puntuación depende del tiempo real que te mantengas en la ola. Las maniobras son visuales y no pueden alterar el resultado enviado al servidor. La puntuación de surf y los Puntos KINGO son conceptos diferentes.</p>'+
    '</section>';
  }
  function adminHtml(){
    return '<div id="surf-admin-root">'+
      '<div class="card"><h2 style="margin-top:0">🌊 Configuración de Surf KINGO</h2><p class="mute">Administra la duración, los límites diarios y las recompensas. Los cambios no alteran récords ni resultados anteriores.</p>'+
        '<div id="surf-admin-fields" class="mute">Cargando configuración…</div>'+
      '</div>'+
      '<div class="card"><div class="row"><b>🏆 Ranking de hoy</b><span class="tag">Resultados individuales</span></div><div id="surf-admin-ranking" class="mute" style="margin-top:8px">Cargando…</div></div>'+
      '<div class="card"><b>🎖️ Cierre del podio diario</b><p class="mute">Cierra el podio de un día anterior. Cada persona recibe el premio correspondiente una sola vez. El cierre no se puede repetir.</p><div class="row"><input id="surf-admin-close-date" type="date" style="max-width:190px"><button type="button" onclick="surfKingoCloseDay()">Cerrar podio seleccionado</button></div><p id="surf-admin-close-status" class="mute" aria-live="polite"></p></div>'+
    '</div>';
  }
  function setText(id,value){const el=$(id);if(el)el.textContent=String(value==null?'':value);}
  function setHtml(id,value){const el=$(id);if(el)el.innerHTML=value;}
  function fmt(n){return Math.max(0,Number(n)||0).toLocaleString('es-CO');}
  function drawIdle(){
    if(!canvas)return;
    drawScene(0,null);
  }
  function ensureStyles(){
    if($('surf-kingo-styles'))return;
    const st=document.createElement('style');st.id='surf-kingo-styles';
    st.textContent='#surf-canvas{max-width:100%;background:#bcecf2}#surf-kingo-root button:disabled{opacity:.55;cursor:not-allowed}#surf-kingo-root .surf-rank{display:grid;grid-template-columns:30px 1fr auto;gap:8px;padding:7px 9px;border-bottom:1px solid var(--line);align-items:center}#surf-admin-root textarea{font-family:ui-monospace,monospace;font-size:.85rem}#surf-admin-root label{display:block;font-weight:700;font-size:.88rem;margin:8px 0 3px}';
    document.head.appendChild(st);
  }
  function loadUser(){
    const c=ctx();if(!c?.S?.ced)return Promise.reject(new Error('No se pudo identificar tu sesión de KINGO.'));
    return rpc('surf_kingo_usuario',{p_ced:c.S.ced,p_clave:c.S.clave}).then(data=>{
      userState=data||{};userCedula=String(c.S.ced);
      setText('surf-best',fmt(userState.record));setText('surf-last',fmt(userState.last_score));
      setText('surf-points',fmt(userState.points_today));setText('surf-runs',fmt(userState.sessions_today));
      setText('surf-time-tag',(Number(userState.duracion_segundos)||120)+' segundos');
      const left=Math.max(0,Number(userState.sessions_remaining)||0);
      const hasActiveSession=!!userState.active_session;
      const active=!!userState.activo&&(left>0||hasActiveSession);
      const start=$('surf-start');if(start){start.disabled=!active;start.textContent=hasActiveSession?'↻ Continuar partida':(active?'▶ Comenzar a surfear':(!userState.activo?'Juego temporalmente desactivado':'Sin partidas disponibles hoy'));}
      setText('surf-overlay-note',!userState.activo?'El administrador ha desactivado temporalmente el juego.':(hasActiveSession?'Tienes una partida en curso. Puedes continuarla.':(left===0?'Alcanzaste el límite diario de partidas.':'Tienes '+left+' partidas disponibles hoy.')));
      renderRanking(userState.daily_ranking||[]);
      return data;
    });
  }
  function renderRanking(rows){
    if(!rows||!rows.length){setHtml('surf-ranking','<p class="mute">Aún no hay resultados hoy. ¡Sé el primero en surfear!</p>');return;}
    setHtml('surf-ranking',rows.map((r,i)=>'<div class="surf-rank"><b>'+(i+1)+'.</b><span>'+esc(r.nombre||'Participante')+'</span><b>'+fmt(r.puntaje)+' pts</b></div>').join(''));
  }
  function initCanvas(){
    canvas=$('surf-canvas');if(!canvas)return;
    gctx=canvas.getContext('2d');drawIdle();
    canvas.onmousemove=e=>{
      if(!game||!game.running)return;
      const rect=canvas.getBoundingClientRect(),x=(e.clientX-rect.left)/rect.width;
      game.mouseLean=Math.max(-1,Math.min(1,(x-.5)*2));
    };
    canvas.onmousedown=e=>{if(game&&game.running){e.preventDefault();jump();}};
    canvas.oncontextmenu=e=>e.preventDefault();
  }
  function jump(){
    if(!game||!game.running||game.jumping)return;
    // Altura positiva = subir en pantalla. La gravedad reduce la velocidad
    // hasta el punto máximo y después provoca el descenso natural.
    game.vy=540;game.jumping=true;game.jumpAt=game.elapsed;game.jumpDuration=0;
    setText('surf-status','¡Aprovecha la ola!');
  }
  function onKeyDown(e){
    if(!game||!game.running)return;
    const t=e.target;if(t&&(/^(INPUT|TEXTAREA|SELECT|BUTTON)$/.test(t.tagName)||t.isContentEditable))return;
    const k=String(e.key||'').toLowerCase();
    if(['arrowleft','arrowright','arrowup',' ','a','d','w','s'].includes(k))e.preventDefault();
    keys[k]=true;
    if((k===' '||k==='arrowup'||k==='w')&&!e.repeat)jump();
  }
  function onKeyUp(e){keys[String(e.key||'').toLowerCase()]=false;}
  function bindControls(){
    if(handlers)return;
    handlers={down:onKeyDown,up:onKeyUp};
    document.addEventListener('keydown',handlers.down,{passive:false});
    document.addEventListener('keyup',handlers.up);
  }
  function unbindControls(){
    if(!handlers)return;
    document.removeEventListener('keydown',handlers.down);
    document.removeEventListener('keyup',handlers.up);
    handlers=null;keys={};
  }
  async function start(){
    if(game&&game.running)return;
    const c=ctx();if(!c?.S?.ced)return;
    const button=$('surf-start');if(button){button.disabled=true;button.textContent='Preparando…';}
    try{
      await loadUser();
      const session=await rpc('surf_kingo_iniciar_partida',{p_ced:c.S.ced,p_clave:c.S.clave});
      await loadUser();
      const duration=Math.max(30,Number(userState?.active_duration_seconds)||Number(userState?.duracion_segundos)||120);
      const elapsed=Math.max(0,Number(userState?.active_elapsed_seconds)||0);
      game={id:session,running:true,elapsed:elapsed,duration:duration,score:Math.floor((elapsed/duration)*1200),distance:Math.floor(elapsed*8),tricks:0,events:[],lastTrick:-2000,
        lean:0,mouseLean:0,airY:0,vy:0,jumping:false,jumpAt:0,jumpDuration:0,obstacles:[],spawn:1.3,balance:100,world:elapsed};
      finishing=false;lastFrame=0;setText('surf-status',elapsed>0?'Retomando tu partida…':'¡La ola es tuya!');setText('surf-hint','Mantén el equilibrio y busca aterrizajes limpios.');
      const overlay=$('surf-overlay');if(overlay)overlay.style.display='none';
      bindControls();cancelAnimationFrame(raf);raf=requestAnimationFrame(loop);
    }catch(e){
      if(button){button.disabled=false;button.textContent='▶ Comenzar a surfear';}
      setText('surf-overlay-note',e.message||'No se pudo iniciar la partida.');
    }
  }
  function loop(ts){
    if(!game||!game.running||finishing)return;
    const dt=lastFrame?Math.min(.04,(ts-lastFrame)/1000):.016;lastFrame=ts;
    game.elapsed+=dt;game.world+=dt;
    const duration=game.duration;
    const left= Math.max(0,duration-game.elapsed);
    setText('surf-time-tag',Math.ceil(left)+' s');
    const steer=(keys.arrowleft||keys.a?-1:0)+(keys.arrowright||keys.d?1:0);
    const stabilizing=!!(keys.arrowdown||keys.s);
    const target=stabilizing?0:(steer?steer:game.mouseLean*.85);
    game.lean+=(target-game.lean)*Math.min(1,dt*(stabilizing?7:4.5));
    if(stabilizing)game.balance=Math.min(100,game.balance+dt*17);
    else if(Math.abs(game.lean)>.88)game.balance-=dt*13;
    else game.balance=Math.min(100,game.balance+dt*5);
    const speed=300+Math.min(170,game.elapsed*1.25);
    game.spawn-=dt;
    if(game.spawn<=0){
      game.obstacles.push({x:1000,y:0,lane:(Math.random()-.5)*1.45});
      game.spawn=2.1+Math.random()*1.25;
    }
    game.obstacles.forEach(o=>{o.x-=speed*dt;});
    game.obstacles=game.obstacles.filter(o=>o.x>-80);
    const playerX=270+game.lean*115;
    game.obstacles.forEach(o=>{
      if(!o.hit&&Math.abs(o.x-playerX)<38&&game.airY<38&&Math.abs(game.lean-o.lane)<.68){o.hit=true;game.balance-=28;setText('surf-status','¡Cuidado con la boya!');}
    });
    if(game.jumping){
      game.vy-=1250*dt;
      game.airY+=game.vy*dt;
      if(game.airY<=0){
        game.airY=0;game.vy=0;game.jumping=false;
        game.jumpDuration=game.elapsed-game.jumpAt;
        if(game.jumpDuration>=.42&&game.elapsed-game.lastTrick>=1.2){
          game.events.push({type:'trick',t:Math.max(0,Math.floor(game.elapsed*1000))});
          game.lastTrick=game.elapsed;game.tricks++;setText('surf-status','¡Maniobra limpia!');
        }else setText('surf-status','Buen aterrizaje. Sigue intentándolo.');
      }
    }
    game.balance=Math.max(0,Math.min(100,game.balance));
    game.distance=Math.floor(game.elapsed*8);
    game.score=Math.floor((game.elapsed/game.duration)*1200);
    setText('surf-live-score',fmt(game.score));
    const bar=$('surf-balance');if(bar){bar.style.width=game.balance+'%';bar.style.background=game.balance<30?'#d94b50':'#0e8f83';}
    drawScene(game.world,game);
    if(game.balance<=0){finish('caida');return;}
    if(game.elapsed>=duration){finish('tiempo');return;}
    raf=requestAnimationFrame(loop);
  }
  function waveY(x,t){return 365+Math.sin(x*.012+t*2.1)*17+Math.sin(x*.025-t*1.2)*8;}
  function drawScene(t,g){
    if(!gctx||!canvas)return;
    const c=gctx,w=canvas.width,h=canvas.height;
    const sky=c.createLinearGradient(0,0,0,390);sky.addColorStop(0,'#b9ecf6');sky.addColorStop(1,'#f5fcf8');
    c.fillStyle=sky;c.fillRect(0,0,w,h);
    c.fillStyle='#ffe08a';c.beginPath();c.arc(790,105,48,0,Math.PI*2);c.fill();
    c.fillStyle='#5cae9c';c.beginPath();c.moveTo(0,300);c.quadraticCurveTo(130,190,260,285);c.quadraticCurveTo(380,210,510,295);c.lineTo(510,365);c.lineTo(0,365);c.fill();
    c.fillStyle='#178ca0';c.beginPath();c.moveTo(0,330);for(let x=0;x<=w;x+=12)c.lineTo(x,waveY(x,t));c.lineTo(w,h);c.lineTo(0,h);c.closePath();c.fill();
    c.fillStyle='#49b9c3';c.beginPath();c.moveTo(0,365);for(let x=0;x<=w;x+=12)c.lineTo(x,waveY(x,t)+20);c.lineTo(w,h);c.lineTo(0,h);c.closePath();c.fill();
    c.strokeStyle='rgba(255,255,255,.75)';c.lineWidth=5;c.beginPath();for(let x=0;x<=w;x+=10){const y=waveY(x,t)-4;if(x===0)c.moveTo(x,y);else c.lineTo(x,y);}c.stroke();
    if(g){
      g.obstacles.forEach(o=>{
        const y=waveY(o.x,t);
        c.fillStyle='#f59e0b';c.beginPath();c.arc(o.x,y-19,15,Math.PI,Math.PI*2);c.fill();
        c.fillStyle='#fff7df';c.fillRect(o.x-3,y-18,6,14);
        c.fillStyle='#c2410c';c.fillRect(o.x-12,y-7,24,8);
      });
      const px=270+g.lean*115,py=waveY(px,t)-25-g.airY;
      c.save();c.translate(px,py);c.rotate(g.lean*.24);
      c.fillStyle='#f5c36b';c.beginPath();c.ellipse(0,18,58,9,0,0,Math.PI*2);c.fill();
      c.fillStyle='#0e7490';c.beginPath();c.ellipse(0,16,49,6,0,0,Math.PI*2);c.fill();
      c.strokeStyle='#173b54';c.lineWidth=8;c.lineCap='round';
      c.beginPath();c.moveTo(-2,5);c.lineTo(2,-26);c.lineTo(-16,-43);c.moveTo(2,-26);c.lineTo(20,-39);c.stroke();
      c.fillStyle='#f0b37e';c.beginPath();c.arc(2,-53,13,0,Math.PI*2);c.fill();
      c.fillStyle='#174b68';c.beginPath();c.arc(0,-58,14,Math.PI,Math.PI*2);c.fill();
      c.restore();
      c.fillStyle='rgba(255,255,255,.9)';c.font='700 22px system-ui';c.fillText('SURF KINGO',24,42);
      c.fillStyle='rgba(8,48,69,.75)';c.font='700 19px system-ui';c.fillText('TRUCOS  '+g.tricks,24,72);
    }else{
      const px=270,py=waveY(px,t)-25;
      c.save();c.translate(px,py);
      c.fillStyle='#f5c36b';c.beginPath();c.ellipse(0,18,58,9,0,0,Math.PI*2);c.fill();
      c.fillStyle='#0e7490';c.beginPath();c.ellipse(0,16,49,6,0,0,Math.PI*2);c.fill();
      c.strokeStyle='#173b54';c.lineWidth=8;c.beginPath();c.moveTo(0,5);c.lineTo(0,-30);c.stroke();
      c.fillStyle='#f0b37e';c.beginPath();c.arc(0,-52,13,0,Math.PI*2);c.fill();
      c.restore();
    }
    c.fillStyle='rgba(255,255,255,.55)';for(let i=0;i<7;i++){const x=(i*173+t*65)%w,y=330+(i%3)*33;c.fillRect(x,y,35,3);}
  }
  async function finish(reason){
    if(!game||!game.running||finishing)return;
    finishing=true;game.running=false;cancelAnimationFrame(raf);unbindControls();
    setText('surf-status','Guardando tu resultado…');setText('surf-hint','Validando la partida en KINGO.');
    const c=ctx(),snapshot=game;
    try{
      const result=await rpc('surf_kingo_finalizar_partida',{
        p_ced:c.S.ced,p_clave:c.S.clave,p_sesion:snapshot.id,p_eventos:snapshot.events,p_motivo:reason
      });
      setText('surf-best',fmt(result.record));setText('surf-last',fmt(result.score));
      setText('surf-points',fmt(result.points_today));setText('surf-runs',fmt(result.sessions));
      setText('surf-live-score',fmt(result.score));
      setText('surf-status',result.new_record?'🏆 ¡Nuevo récord personal!':'¡Buena sesión de surf!');
      setText('surf-hint','Distancia: '+fmt(result.distance)+' m · Puntuación validada por tiempo · Puntos KINGO ganados: '+fmt(result.points_earned));
      setHtml('surf-overlay','<div style="max-width:420px;background:rgba(255,255,255,.97);color:#12334a;padding:22px;border-radius:16px;text-align:center;box-shadow:0 12px 34px rgba(0,0,0,.2)"><div style="font-size:2.8rem">🏆</div><h3>'+(result.new_record?'¡Nuevo récord!':'¡Partida finalizada!')+'</h3><div style="font-size:2rem;font-weight:900;color:#075985">'+fmt(result.score)+' pts surf</div><p>Distancia: '+fmt(result.distance)+' m · Resultado validado por el servidor</p><p style="font-weight:800;color:#0e8f83">+'+fmt(result.points_earned)+' Puntos KINGO</p><button type="button" id="surf-start">↻ Jugar de nuevo</button></div>');
      const overlay=$('surf-overlay');if(overlay)overlay.style.display='flex';
      try{await loadUser();}catch(refreshError){setText('surf-hint','Resultado guardado. No se pudo actualizar el panel; vuelve a cargarlo.');}
    }catch(e){
      setText('surf-status','No se pudo guardar la partida');
      setText('surf-hint',e.message||'Intenta recuperar el resultado o vuelve a iniciar una partida.');
      setHtml('surf-overlay','<div style="max-width:420px;background:#fff;color:#12334a;padding:22px;border-radius:16px;text-align:center"><h3>No se pudo guardar</h3><p>'+esc(e.message)+'</p><button type="button" id="surf-retry">Reintentar guardado</button></div>');
      const retry=$('surf-retry');if(retry)retry.onclick=()=>retryFinish(snapshot,reason);
      const overlay=$('surf-overlay');if(overlay)overlay.style.display='flex';
    }finally{
      game=null;finishing=false;
      const startBtn=$('surf-start');if(startBtn)startBtn.onclick=start;
      const retryBtn=$('surf-retry');if(retryBtn)retryBtn.onclick=()=>retryFinish(snapshot,reason);
    }
  }
  async function retryFinish(snapshot,reason){
    const c=ctx();if(!c?.S?.ced)return;
    const retry=$('surf-retry');if(retry){retry.disabled=true;retry.textContent='Guardando…';}
    try{
      const result=await rpc('surf_kingo_finalizar_partida',{p_ced:c.S.ced,p_clave:c.S.clave,p_sesion:snapshot.id,p_eventos:snapshot.events,p_motivo:reason});
      setText('surf-status','Resultado guardado');setText('surf-last',fmt(result.score));setText('surf-best',fmt(result.record));
      setText('surf-points',fmt(result.points_today));setText('surf-hint','Puntos KINGO ganados: '+fmt(result.points_earned));
      try{await loadUser();}catch(refreshError){setText('surf-hint','Resultado guardado. Recarga el panel para actualizar tus datos.');}const overlay=$('surf-overlay');if(overlay)overlay.style.display='none';
    }catch(e){setText('surf-hint',e.message||'No se pudo guardar.');if(retry){retry.disabled=false;retry.textContent='Reintentar guardado';}}
  }
  async function adminInit(){
    const c=ctx();if(!c?.S?.a||!c.S.clave)return;
    const host=$('surf-admin-fields');if(host)host.textContent='Cargando configuración…';
    try{
      adminState=await rpc('surf_kingo_admin_estado',{p_admin:c.S.clave});
      const cfg=adminState.config||{};
      setHtml('surf-admin-fields',
        '<div class="row" style="align-items:flex-end;gap:14px;flex-wrap:wrap"><div><label><input id="surf-admin-active" type="checkbox" '+(cfg.activo?'checked':'')+' style="width:auto;margin-right:6px">Juego activo</label></div>'+
        '<div style="width:150px"><label for="surf-admin-duration">Duración (segundos)</label><input id="surf-admin-duration" type="number" min="30" max="180" value="'+Number(cfg.duracion_segundos||120)+'"></div>'+
        '<div style="width:160px"><label for="surf-admin-sessions">Partidas máximas por día</label><input id="surf-admin-sessions" type="number" min="1" max="100" value="'+Number(cfg.limite_partidas_diarias||20)+'"></div>'+
        '<div style="width:160px"><label for="surf-admin-points">Máximo Puntos KINGO al día</label><input id="surf-admin-points" type="number" min="0" max="1000" value="'+Number(cfg.limite_puntos_diarios||100)+'"></div></div>'+
        '<label for="surf-admin-rewards">Recompensas por récord (JSON)</label><textarea id="surf-admin-rewards" rows="4">'+esc(JSON.stringify(cfg.recompensas||[],null,2))+'</textarea>'+
        '<label for="surf-admin-podium">Premios del podio (JSON: primero, segundo, tercero)</label><input id="surf-admin-podium" value="'+esc(JSON.stringify(cfg.premios_podio||[100,60,30]))+'">'+
        '<button type="button" onclick="surfKingoAdminSave()">Guardar configuración</button><span id="surf-admin-save-status" class="mute" style="margin-left:10px"></span>'+
        '<p class="mute" style="font-size:.82rem">Los rangos de récord se entregan una sola vez por umbral alcanzado. El podio se cierra desde la sección inferior.</p>'
      );
      setHtml('surf-admin-ranking',(adminState.today_ranking||[]).map((r,i)=>'<div class="surf-rank"><b>'+(i+1)+'.</b><span>'+esc(r.nombre)+' · '+fmt(r.partidas)+' partidas</span><b>'+fmt(r.puntaje)+' pts</b></div>').join('')||'<p class="mute">Aún no hay resultados hoy.</p>');
      const date=$('surf-admin-close-date');if(date&&!date.value)date.value=yesterdayBogota();
      const status=$('surf-admin-close-status');if(status)status.textContent=adminState.yesterday_closed?'El podio de ayer ya está cerrado.':'El podio de ayer está pendiente de cierre.';
    }catch(e){if(host)host.innerHTML='<p class="err">No se pudo cargar la configuración: '+esc(e.message)+'</p>';throw e;}
  }
  function yesterdayBogota(){
    const d=new Date(Date.now()-86400000),p=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Bogota',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(d);
    const v={};p.forEach(x=>{v[x.type]=x.value;});return v.year+'-'+v.month+'-'+v.day;
  }
  async function adminSave(){
    const c=ctx();if(!c?.S?.a||!c.S.clave)return;
    let rewards,podium;
    try{rewards=JSON.parse($('surf-admin-rewards').value);podium=JSON.parse($('surf-admin-podium').value);}catch(e){setText('surf-admin-save-status','Revisa el formato JSON.');return;}
    const config={activo:!!$('surf-admin-active').checked,duracion_segundos:Number($('surf-admin-duration').value),limite_partidas_diarias:Number($('surf-admin-sessions').value),limite_puntos_diarios:Number($('surf-admin-points').value),recompensas:rewards,premios_podio:podium};
    const status=$('surf-admin-save-status');if(status)status.textContent='Guardando…';
    try{adminState=await rpc('surf_kingo_admin_guardar_config',{p_admin:c.S.clave,p_config:config});if(status)status.textContent='Configuración guardada.';await adminInit();}
    catch(e){if(status)status.textContent=e.message||'No se pudo guardar.';}
  }
  async function closeDay(){
    const c=ctx(),date=$('surf-admin-close-date')?.value;if(!c?.S?.a||!date)return;
    if(!confirm('¿Cerrar definitivamente el podio de Surf KINGO del '+date+'? Esta acción no se puede repetir.'))return;
    const status=$('surf-admin-close-status');if(status)status.textContent='Cerrando podio…';
    try{const r=await rpc('surf_kingo_admin_cerrar_dia',{p_admin:c.S.clave,p_fecha:date});if(status)status.textContent='Podio cerrado. Premios entregados: '+(r.awarded||[]).length+'.';await adminInit();}
    catch(e){if(status)status.textContent=e.message||'No se pudo cerrar el podio.';}
  }
  function init(){
    ensureStyles();initCanvas();
    const startBtn=$('surf-start');if(startBtn)startBtn.onclick=start;
    loadUser().catch(e=>{setText('surf-status','No se pudo cargar Surf KINGO');setText('surf-hint',e.message||'Error de conexión');});
  }
  function cleanup(){
    if(game&&game.running)finish('caida');
    cancelAnimationFrame(raf);unbindControls();game=null;
  }
  window.surfKingoHtml=userHtml;
  window.surfKingoInit=init;
  window.surfKingoCleanup=cleanup;
  window.surfKingoAdminHtml=adminHtml;
  window.surfKingoAdminInit=adminInit;
  window.surfKingoAdminSave=adminSave;
  window.surfKingoCloseDay=closeDay;
})();