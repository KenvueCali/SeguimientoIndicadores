/* KinGo Dibuja y Adivina · modo clásico
   Salas privadas por código, turnos alternos frase/dibujo y álbum final.
   No otorga puntos en esta primera versión. */
(function(){
  'use strict';
  const $ = (sel, root=document) => root.querySelector(sel);
  const esc = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const context = () => window.getSalaJuegosContext?.();
  const rpc = (name,args) => window.rpc(name,args);
  const KEY = 'kingo-dibujo-active-room';
  let rootEl=null, roomId=null, state=null, channel=null, pollTimer=null, clockTimer=null;
  let loading=false, saving=false, drawing=false, strokes=[], activeStroke=null, color='#26334a', brushSize=5;
  let draftTimer=null, lastSignature='', paused=true, lastError='', activeTurnKey='';

  function creds(){
    const c=context();
    if(!c?.S?.ced || !c?.S?.clave) throw new Error('No pudimos validar tu sesión. Vuelve a ingresar a KinGo.');
    return {p_ced:c.S.ced,p_clave:c.S.clave};
  }
  function root(){ return rootEl && rootEl.isConnected ? rootEl : document.getElementById('kingo-dibujo-root'); }
  function styles(){
    if($('#kgd-style')) return;
    const st=document.createElement('style'); st.id='kgd-style';
    st.textContent=`
      #kingo-dibujo-root{min-width:0}
      .kgd-shell{display:grid;gap:12px}
      .kgd-hero{border-radius:18px;padding:20px;color:#fff;background:linear-gradient(130deg,#202d61,#4b3e87 60%,#247b82);display:flex;justify-content:space-between;align-items:center;gap:16px;flex-wrap:wrap}
      .kgd-hero h2{margin:2px 0 5px;color:#fff;font-size:1.55rem}
      .kgd-hero p{margin:0;color:#e4e9ff}
      .kgd-card{border:1px solid var(--line);border-radius:15px;background:var(--card,#fff);padding:15px;min-width:0}
      .kgd-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px}
      .kgd-card input,.kgd-card select,.kgd-card textarea{width:100%;box-sizing:border-box}
      .kgd-card textarea{min-height:110px;resize:vertical}
      .kgd-muted{color:var(--muted,#68738a);font-size:.88rem}
      .kgd-players{display:flex;gap:7px;flex-wrap:wrap;margin-top:10px}
      .kgd-player{border:1px solid var(--line);border-radius:999px;padding:7px 11px;background:var(--bg,#f7f8fc);font-size:.88rem}
      .kgd-progress{height:8px;border-radius:99px;background:#e8ebf3;overflow:hidden;margin:9px 0}
      .kgd-progress i{display:block;height:100%;background:linear-gradient(90deg,#4769dc,#28a58d);transition:width .25s}
      .kgd-clock{font-weight:900;font-size:1.2rem;font-variant-numeric:tabular-nums;padding:8px 13px;border-radius:99px;background:#eef2ff;color:#304a9b;white-space:nowrap}
      .kgd-clock.urgent{background:#fff0e9;color:#b43e32;animation:kgdPulse .45s infinite alternate}
      @keyframes kgdPulse{to{transform:scale(1.04)}}
      .kgd-prompt{background:#f5f6ff;border:1px solid #dfe4ff;border-radius:13px;padding:13px;margin:10px 0;color:#25345c}
      .kgd-canvas-wrap{border:1px solid #d8deea;border-radius:12px;overflow:hidden;background:#fff;touch-action:none}
      .kgd-canvas{display:block;width:100%;height:auto;touch-action:none;cursor:crosshair}
      .kgd-tools{display:flex;gap:7px;align-items:center;flex-wrap:wrap;margin:10px 0}
      .kgd-tools button{padding:7px 10px}
      .kgd-color{width:28px;height:28px;padding:0!important;border-radius:50%;border:2px solid #fff!important;box-shadow:0 0 0 1px #9aa4b8}
      .kgd-color.on{box-shadow:0 0 0 3px #526bd2}
      .kgd-preview{display:block;width:100%;max-width:460px;background:#fff;border:1px solid #dce1ec;border-radius:10px}
      .kgd-album{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:12px}
      .kgd-chain{border:1px solid var(--line);border-radius:14px;padding:12px;background:var(--card,#fff);min-width:0}
      .kgd-step{padding:9px 0;border-top:1px solid var(--line);display:grid;gap:6px}
      .kgd-step:first-of-type{border-top:0}
      .kgd-step-label{font-size:.76rem;font-weight:800;letter-spacing:.04em;text-transform:uppercase;color:#68738a}
      .kgd-actions{display:flex;gap:8px;flex-wrap:wrap;align-items:center}
      .kgd-wait{padding:16px;border-radius:13px;background:#f3f6fc;text-align:center}
      .kgd-error{padding:12px;border-radius:12px;background:#fff0ed;color:#9e3029}
      @media(max-width:600px){.kgd-hero{padding:15px}.kgd-hero h2{font-size:1.25rem}.kgd-card{padding:12px}.kgd-album{grid-template-columns:1fr}}
      @media(prefers-reduced-motion:reduce){.kgd-clock.urgent{animation:none}}
    `;
    document.head.appendChild(st);
  }
  function signature(s){
    if(!s)return '';
    const r={...(s.room||{}),remaining_seconds:0};
    return JSON.stringify({room:r,players:s.players,my_turn:s.my_turn,album:s.album});
  }
  function setRoomId(id){
    roomId=id||null;
    try{if(roomId)localStorage.setItem(KEY,roomId);else localStorage.removeItem(KEY);}catch(e){}
  }
  function phaseName(phase){
    if(phase===0)return 'Escribe una frase';
    return phase%2===1?'Dibuja lo que recibiste':'Interpreta el dibujo';
  }
  function phaseDescription(phase){
    if(phase===0)return 'Inicia una historia con una frase. Los demás no verán tu texto hasta el final.';
    return phase%2===1?'Representa con un dibujo la frase que te entregaron. No escribas palabras en el lienzo.':'Mira el dibujo anterior y escribe qué crees que representa.';
  }
  function shell(content){
    return '<div class="kgd-shell"><div class="kgd-hero"><div><div style="font-size:.76rem;letter-spacing:.12em;text-transform:uppercase;opacity:.82">Sala de juegos · Juego clásico</div><h2>✏️ KinGo Dibuja y Adivina</h2><p>Una frase se convierte en dibujo, luego en otra interpretación… hasta revelar la historia.</p></div><div style="font-size:2.8rem" aria-hidden="true">🎨</div></div>'+content+'</div>';
  }
  function renderLobby(message=''){
    const r=root(); if(!r)return;
    lastSignature='';
    r.innerHTML=shell(`
      <div class="kgd-grid">
        <section class="kgd-card">
          <h3 style="margin:0 0 5px">Crear una sala</h3>
          <p class="kgd-muted">Tú serás el anfitrión. Comparte el código para que se unan los demás.</p>
          <label for="kgd-max">Máximo de participantes</label>
          <select id="kgd-max"><option value="6">6 jugadores</option><option value="8">8 jugadores</option><option value="10">10 jugadores</option><option value="12" selected>12 jugadores</option></select>
          <label for="kgd-duration" style="margin-top:9px">Tiempo por turno</label>
          <select id="kgd-duration"><option value="60">60 segundos</option><option value="90" selected>90 segundos</option><option value="120">120 segundos</option><option value="180">180 segundos</option></select>
          <button type="button" style="width:100%;margin-top:12px" onclick="kingoDibujoCrear()">＋ Crear sala</button>
          <p class="kgd-muted" style="margin:8px 0 0">Se necesitan al menos 3 personas para iniciar.</p>
        </section>
        <section class="kgd-card">
          <h3 style="margin:0 0 5px">Unirme a una sala</h3>
          <p class="kgd-muted">Escribe el código que te compartió quien creó la partida.</p>
          <label for="kgd-code">Código de sala</label>
          <input id="kgd-code" maxlength="6" autocomplete="off" placeholder="Ej. A4K8Q2" style="text-transform:uppercase;letter-spacing:.14em;font-weight:900">
          <button type="button" class="sec" style="width:100%;margin-top:12px" onclick="kingoDibujoUnirse()">Entrar a la sala</button>
          <p class="kgd-muted" style="margin:8px 0 0">Las salas son privadas: solo entra quien tenga el código.</p>
        </section>
      </div>
      ${message?'<div class="kgd-error" role="alert">'+esc(message)+'</div>':''}
      <section class="kgd-card"><b>¿Cómo funciona?</b><div class="kgd-grid" style="margin-top:10px">
        <div><b>1. Escribe</b><p class="kgd-muted">Cada jugador inicia con una frase.</p></div>
        <div><b>2. Dibuja</b><p class="kgd-muted">La frase pasa a otra persona para dibujarla.</p></div>
        <div><b>3. Interpreta</b><p class="kgd-muted">Otro jugador escribe lo que cree que ve.</p></div>
        <div><b>4. Revela</b><p class="kgd-muted">Al final se muestran todas las transformaciones.</p></div>
      </div><p class="kgd-muted" style="margin:10px 0 0">Primera versión de prueba: no entrega puntos ni modifica el ranking de KinGo.</p></section>
    `);
  }
  function renderLobbyRoom(){
    const r=root(), room=state?.room, players=state?.players||[];
    if(!r||!room)return;
    lastSignature=signature(state);
    r.innerHTML=shell(`
      <section class="kgd-card">
        <div class="kgd-actions" style="justify-content:space-between">
          <div><div class="kgd-muted">Código para compartir</div><div style="font-size:2rem;font-weight:950;letter-spacing:.18em;color:#344f9e">${esc(room.code)}</div></div>
          <div class="kgd-actions"><button type="button" class="sec" onclick="kingoDibujoCopiar()">Copiar código</button><button type="button" class="sec" onclick="kingoDibujoSalir()">Volver</button></div>
        </div>
        <p class="kgd-muted">Esperando participantes. Comparte el código de seis caracteres.</p>
        <div class="kgd-players">${players.map((p,i)=>'<span class="kgd-player">'+(i===0?'👑 ':'👤 ')+esc(p.name)+'</span>').join('')}</div>
        <div class="kgd-muted" style="margin-top:10px">${players.length} de ${Number(room.max_players)||12} participantes · mínimo 3</div>
        ${room.is_creator?'<button type="button" style="margin-top:14px" onclick="kingoDibujoIniciar()" '+(players.length<3?'disabled':'')+'>▶ Iniciar partida</button>':'<div class="kgd-wait" style="margin-top:14px">El anfitrión iniciará cuando todos estén listos.</div>'}
      </section>
    `);
  }
  function drawStrokes(canvas, list){
    if(!canvas)return;
    const c=canvas.getContext('2d'); if(!c)return;
    c.clearRect(0,0,canvas.width,canvas.height); c.fillStyle='#fff';c.fillRect(0,0,canvas.width,canvas.height);
    (Array.isArray(list)?list:[]).forEach(st=>{
      const pts=Array.isArray(st.points)?st.points:[]; if(!pts.length)return;
      c.strokeStyle=/^#[0-9a-fA-F]{6}$/.test(st.color||'')?st.color:'#26334a';
      c.lineWidth=Math.max(1,Math.min(30,Number(st.size)||5));c.lineCap='round';c.lineJoin='round';
      c.beginPath();c.moveTo(Number(pts[0][0])||0,Number(pts[0][1])||0);
      if(pts.length===1){c.lineTo((Number(pts[0][0])||0)+.1,(Number(pts[0][1])||0)+.1);}
      for(let i=1;i<pts.length;i++)c.lineTo(Number(pts[i][0])||0,Number(pts[i][1])||0);
      c.stroke();
    });
  }
  function promptHtml(turn){
    const prev=turn?.previous;
    if(!prev)return '<div class="kgd-prompt"><b>Tu frase inicia esta cadena.</b><div class="kgd-muted">Escribe algo corto, claro y divertido.</div></div>';
    if(prev.skipped)return '<div class="kgd-prompt"><b>El turno anterior quedó sin respuesta.</b><div class="kgd-muted">Continúa la cadena con tu propia interpretación.</div></div>';
    if(prev.kind==='frase')return '<div class="kgd-prompt"><b>Frase que recibiste</b><p style="font-size:1.1rem;margin:7px 0 0;white-space:pre-wrap">'+esc(prev.payload?.text||'')+'</p></div>';
    return '<div class="kgd-prompt"><b>Dibujo que recibiste</b><canvas class="kgd-preview" id="kgd-prev-canvas" width="800" height="520" aria-label="Dibujo recibido"></canvas></div>';
  }
  function renderPlay(){
    const r=root(), room=state?.room, turn=state?.my_turn;
    if(!r||!room)return;
    if(!turn){r.innerHTML=shell('<div class="kgd-wait">Preparando tu turno…</div>');return;}
    lastSignature=signature(state);
    const phase=Number(room.phase)||0, completed=!!turn.completed;
    strokes=Array.isArray(turn.payload?.strokes)?turn.payload.strokes.map(x=>({color:x.color,size:x.size,points:(x.points||[]).map(p=>[Number(p[0]),Number(p[1])])})):strokes;
    const prev=turn.previous;
    const turnKey=String(room.phase)+'|'+String(turn.chain_id)+'|'+String(turn.kind);
    if(turnKey!==activeTurnKey){activeTurnKey=turnKey;strokes=Array.isArray(turn.payload?.strokes)?turn.payload.strokes.map(x=>({color:x.color,size:x.size,points:(x.points||[]).map(p=>[Number(p[0]),Number(p[1])])})):[];}
    const isDrawing=turn.kind==='dibujo';
    const inputArea=isDrawing?`
      <div class="kgd-tools">
        <span class="kgd-muted">Color:</span>
        ${['#26334a','#e53935','#1976d2','#15966b','#f0a000','#8e44ad','#111111','#ffffff'].map(c=>'<button type="button" class="kgd-color '+(color===c?'on':'')+'" style="background:'+c+'" aria-label="Color '+c+'" onclick="kingoDibujoColor(\''+c+'\')"></button>').join('')}
        <label style="display:flex;align-items:center;gap:5px;margin:0">Grosor <input id="kgd-brush" type="range" min="2" max="18" value="${brushSize}" style="width:95px" oninput="kingoDibujoBrush(this.value)"></label>
        <button type="button" class="sec" onclick="kingoDibujoUndo()">↶ Deshacer</button>
        <button type="button" class="sec" onclick="kingoDibujoClear()">Limpiar</button>
      </div>
      <div class="kgd-canvas-wrap"><canvas id="kgd-canvas" class="kgd-canvas" width="800" height="520" aria-label="Dibuja con el mouse o el dedo"></canvas></div>
      <p class="kgd-muted">Usa el mouse o el dedo. El dibujo se guarda automáticamente mientras trabajas.</p>
    `:`
      <label for="kgd-text">Tu interpretación</label>
      <textarea id="kgd-text" maxlength="220" placeholder="Escribe lo que crees que representa…">${esc(turn.payload?.text||'')}</textarea>
      <div class="kgd-muted" style="text-align:right"><span id="kgd-char-count">${(turn.payload?.text||'').length}</span>/220 caracteres</div>
    `;
    r.innerHTML=shell(`
      <section class="kgd-card">
        <div class="kgd-actions" style="justify-content:space-between">
          <div><div class="kgd-muted">Sala <b>${esc(room.code)}</b> · Fase ${phase+1} de ${room.total_phases}</div><h3 style="margin:3px 0">${esc(phaseName(phase))}</h3><div class="kgd-muted">${esc(phaseDescription(phase))}</div></div>
          <div class="kgd-clock" id="kgd-clock">${formatTime(room.remaining_seconds)}</div>
        </div>
        <div class="kgd-progress"><i style="width:${Math.min(100,((phase+1)/Math.max(1,room.total_phases))*100)}%"></i></div>
        <div class="kgd-muted">${(state.players||[]).length} participantes en la sala</div>
        ${promptHtml(turn)}
        ${completed?'<div class="kgd-wait"><b>✓ Tu turno quedó guardado.</b><p class="kgd-muted" style="margin:5px 0 0">Esperando a que los demás terminen. La siguiente fase comienza automáticamente.</p></div>':inputArea}
        <div class="kgd-actions" style="margin-top:12px">
          ${completed?'':'<button type="button" onclick="kingoDibujoEnviar()">Enviar turno</button>'}
          <button type="button" class="sec" onclick="kingoDibujoSalir()">Salir de la vista</button>
          <span class="kgd-muted" id="kgd-save-status" aria-live="polite">Guardado automático activado</span>
        </div>
      </section>
      <section class="kgd-card"><b>Progreso de la fase</b><div id="kgd-phase-progress" style="margin-top:7px"></div></section>
    `);
    if(prev?.kind==='dibujo'&&!prev.skipped)drawStrokes($('#kgd-prev-canvas',r),prev.payload?.strokes||[]);
    if(isDrawing&&!completed){
      const canvas=$('#kgd-canvas',r);drawStrokes(canvas,strokes);bindCanvas(canvas);
    }else if(!isDrawing&&!completed){
      const input=$('#kgd-text',r);if(input)input.addEventListener('input',()=>{const c=$('#kgd-char-count',r);if(c)c.textContent=String(input.value.length);scheduleDraft();});
    }
    updateProgress();
    startClock();
  }
  function formatTime(value){
    const n=Math.max(0,Number(value)||0);
    return Math.floor(n/60)+':'+String(n%60).padStart(2,'0');
  }
  function updateProgress(){
    const el=$('#kgd-phase-progress',root());if(!el)return;
    const p=state?.progress||{},players=Array.isArray(p.players)?p.players:[];
    el.innerHTML='<b>'+Number(p.completed||0)+' de '+Number(p.total||0)+' turnos enviados</b><div class="kgd-players">'+players.map(x=>'<span class="kgd-player">'+(x.done?'✓ ':'… ')+esc(x.name)+'</span>').join('')+'</div>';
  }
  function startClock(){
    if(clockTimer)clearInterval(clockTimer);
    clockTimer=setInterval(()=>{
      const el=$('#kgd-clock');if(!el||!state?.room)return;
      const end=Date.parse(state.room.phase_ends_at||'');
      const left=Number.isFinite(end)?Math.max(0,Math.ceil((end-Date.now())/1000)):Number(state.room.remaining_seconds)||0;
      el.textContent=formatTime(left);el.classList.toggle('urgent',left<=15);
    },250);
  }
  function bindCanvas(canvas){
    if(!canvas)return;
    const point=e=>{const rect=canvas.getBoundingClientRect();return [Math.max(0,Math.min(800,(e.clientX-rect.left)*800/rect.width)),Math.max(0,Math.min(520,(e.clientY-rect.top)*520/rect.height))];};
    canvas.addEventListener('pointerdown',e=>{
      if(!state?.my_turn||state.my_turn.completed)return;
      e.preventDefault();drawing=true;const p=point(e);
      activeStroke={color,size:brushSize,points:[p]};strokes.push(activeStroke);
      try{canvas.setPointerCapture(e.pointerId);}catch(x){}
      drawStrokes(canvas,strokes);
    });
    canvas.addEventListener('pointermove',e=>{
      if(!drawing||!activeStroke)return;e.preventDefault();
      const p=point(e);const last=activeStroke.points[activeStroke.points.length-1];
      if(!last||Math.hypot(p[0]-last[0],p[1]-last[1])>1){activeStroke.points.push(p);drawStrokes(canvas,strokes);}
    });
    const finish=()=>{if(!drawing)return;drawing=false;activeStroke=null;scheduleDraft();};
    canvas.addEventListener('pointerup',finish);canvas.addEventListener('pointercancel',finish);canvas.addEventListener('lostpointercapture',finish);
  }
  function currentPayload(){
    const turn=state?.my_turn;
    if(!turn)return {};
    const container=rootEl||document;
    if(turn.kind==='frase')return {text:$('#kgd-text',container)?.value||''};
    return {strokes:strokes};
  }
  function updateLocalPayload(payload){
    if(state?.my_turn)state.my_turn.payload=payload;
    lastSignature=signature(state);
  }
  function scheduleDraft(){
    if(draftTimer)clearTimeout(draftTimer);
    try{if(roomId&&state?.room) localStorage.setItem('kingo-dibujo-draft-'+roomId+'-'+state.room.phase,JSON.stringify(currentPayload()));}catch(e){}
    draftTimer=setTimeout(()=>saveDraft(),1100);
    const status=$('#kgd-save-status');if(status)status.textContent='Guardando cambios…';
  }
  function mergeLocalDraft(next){
    const turn=next?.my_turn,phase=next?.room?.phase;
    if(!turn||turn.completed||!roomId)return next;
    try{
      const raw=localStorage.getItem('kingo-dibujo-draft-'+roomId+'-'+phase);
      if(!raw)return next;
      const draft=JSON.parse(raw);
      if(!draft||typeof draft!=='object')return next;
      if(turn.kind==='frase'&&typeof draft.text==='string'&&draft.text.length<=220)turn.payload={text:draft.text};
      if(turn.kind==='dibujo'&&Array.isArray(draft.strokes)&&draft.strokes.length<=1200)turn.payload={strokes:draft.strokes};
    }catch(e){}
    return next;
  }
  async function saveDraft(){
    if(!roomId||!state?.my_turn||state.my_turn.completed||saving)return;
    const payload=currentPayload();
    const phase=Number(state.room.phase), chainId=state.my_turn.chain_id, savedRoom=roomId;
    saving=true;
    try{
      await rpc('kingo_dibujo_guardar',{...creds(),p_sala:savedRoom,p_fase:phase,p_payload:payload,p_completar:false});
      if(roomId===savedRoom && Number(state?.room?.phase)===phase && state?.my_turn?.chain_id===chainId)updateLocalPayload(payload);
      const status=$('#kgd-save-status');if(status)status.textContent='✓ Borrador guardado';
      try{localStorage.setItem('kingo-dibujo-draft-'+savedRoom+'-'+phase,JSON.stringify(payload));}catch(e){}
    }catch(e){
      const status=$('#kgd-save-status');if(status)status.textContent='No se pudo guardar ahora; reintentaremos.';
    }finally{saving=false;}
  }
  async function sendTurn(){
    if(saving){const status=$('#kgd-save-status',root());if(status)status.textContent='Espera a que termine el guardado automático.';return;}
    if(!state?.my_turn||state.my_turn.completed)return;
    if(draftTimer){clearTimeout(draftTimer);draftTimer=null;}
    const payload=currentPayload();
    const submittedPhase=Number(state.room.phase), submittedChain=state.my_turn.chain_id, submittedRoom=roomId;
    const btn=$('[onclick="kingoDibujoEnviar()"]',root());
    if(btn){btn.disabled=true;btn.textContent='Enviando…';}
    try{
      const next=await rpc('kingo_dibujo_guardar',{...creds(),p_sala:submittedRoom,p_fase:submittedPhase,p_payload:payload,p_completar:true});
      if(roomId===submittedRoom && (!state || Number(state.room.phase)<=Number(next.room.phase)))state=next;
      try{localStorage.removeItem('kingo-dibujo-draft-'+submittedRoom+'-'+submittedPhase);}catch(e){}
      signal();renderState(true);
    }catch(e){alert(e.message||'No se pudo enviar el turno.');}
    finally{if(btn&&btn.isConnected){btn.disabled=false;btn.textContent='Enviar turno';}}
  }
  function drawAlbum(){
    const r=root(),album=state?.album||[];
    if(!r)return;
    lastSignature=signature(state);
    r.innerHTML=shell(`
      <section class="kgd-card">
        <div class="kgd-actions" style="justify-content:space-between"><div><div class="kgd-muted">Partida ${esc(state.room.code)} · ${album.length} historias</div><h3 style="margin:3px 0">🎉 ¡Así cambiaron las historias!</h3><p class="kgd-muted">Cada cadena conserva el orden original de frase, dibujo e interpretación.</p></div><button type="button" class="sec" onclick="kingoDibujoSalir()">Volver a Sala de Juegos</button></div>
      </section>
      <div class="kgd-album">${album.map((chain,i)=>'<article class="kgd-chain"><h3 style="margin:0 0 7px">Historia '+(i+1)+'</h3><div class="kgd-muted">Frase inicial de '+esc(chain.owner)+'</div>'+((chain.steps||[]).map((step,j)=>{
        const label=step.kind==='frase'?(j===0?'Frase inicial':'Interpretación'):'Dibujo';
        let content='';
        if(step.skipped)content='<div class="kgd-muted">Turno omitido por tiempo agotado.</div>';
        else if(step.kind==='frase')content='<div style="white-space:pre-wrap;overflow-wrap:anywhere">'+esc(step.payload?.text||'')+'</div>';
        else content='<canvas class="kgd-preview" width="800" height="520" data-kgd-chain="'+i+'" data-kgd-step="'+j+'"></canvas>';
        return '<div class="kgd-step"><div class="kgd-step-label">'+label+' · '+esc(step.author)+'</div>'+content+'</div>';
      }).join(''))+'</article>').join('')}</div>
      <section class="kgd-card"><b>Partida finalizada</b><p class="kgd-muted">Esta primera versión es recreativa y no asigna puntos al ranking de KinGo.</p><button type="button" onclick="kingoDibujoSalir()">Crear o unirme a otra sala</button></section>
    `);
    album.forEach((chain,i)=>(chain.steps||[]).forEach((step,j)=>{
      if(step.kind==='dibujo'&&!step.skipped){
        const canvas=$('[data-kgd-chain="'+i+'"][data-kgd-step="'+j+'"]',r);
        drawStrokes(canvas,step.payload?.strokes||[]);
      }
    }));
  }
  function renderState(force=false){
    const r=root();if(!r||!state)return;
    const sig=signature(state);
    if(!force&&sig===lastSignature){updateProgress();startClock();return;}
    if(state.room.status!=='jugando'&&clockTimer){clearInterval(clockTimer);clockTimer=null;}
    if(state.room.status==='lobby')renderLobbyRoom();
    else if(state.room.status==='finalizada')drawAlbum();
    else renderPlay();
  }
  async function refresh(force=false){
    if(!roomId||loading||paused)return;
    loading=true;
    try{
      const previousPhase=state?.room?.phase;
      const next=await rpc('kingo_dibujo_estado',{...creds(),p_sala:roomId});
      if(previousPhase!==undefined && Number(next?.room?.phase)!==Number(previousPhase)){if(draftTimer)clearTimeout(draftTimer);draftTimer=null;activeTurnKey='';}
      state=mergeLocalDraft(next);lastError='';renderState(force);
    }catch(e){
      lastError=e.message||'No se pudo actualizar la sala';
      if(!state&&root())root().innerHTML=shell('<div class="kgd-error"><b>No pudimos recuperar la sala.</b><p>'+esc(lastError)+'</p><button type="button" onclick="kingoDibujoRetry()">Reintentar conexión</button><button type="button" class="sec" onclick="kingoDibujoSalir()">Volver</button></div>');
      if(!state)throw e;
      const status=$('#kgd-sync-status',root());if(status)status.textContent='Conexión interrumpida. Reintentando…';
    }finally{loading=false;}
  }
  function signal(){
    try{if(channel)channel.send({type:'broadcast',event:'changed',payload:{at:Date.now()}});}catch(e){}
  }
  async function openRoom(id){
    if(id)setRoomId(id);
    if(!roomId)return;
    paused=false;
    if(pollTimer)clearInterval(pollTimer);
    if(channel&&window.__kingoSb){try{await window.__kingoSb.removeChannel(channel);}catch(e){}}
    channel=null;
    if(window.__kingoSb){
      channel=window.__kingoSb.channel('kingo-dibujo-'+roomId,{config:{broadcast:{self:false}}})
        .on('broadcast',{event:'changed'},()=>refresh(true))
        .subscribe(status=>{if(status==='SUBSCRIBED')refresh(true);});
    }
    await refresh(true);
    pollTimer=setInterval(()=>{if(!document.hidden)refresh();},3500);
  }
  function pause(){
    paused=true;
    if(pollTimer)clearInterval(pollTimer);pollTimer=null;
    if(clockTimer)clearInterval(clockTimer);clockTimer=null;
    if(draftTimer){clearTimeout(draftTimer);draftTimer=null;saveDraft();}
    if(channel&&window.__kingoSb){try{window.__kingoSb.removeChannel(channel);}catch(e){}}
    channel=null;
  }
  async function init(){
    const r=document.getElementById('kingo-dibujo-root');if(!r)return;
    styles();
    if(rootEl!==r){rootEl=r;lastSignature='';}
    if(roomId){
      renderState(true);
      try{await openRoom(roomId);}catch(e){if(root())root().innerHTML=shell('<div class="kgd-error"><b>No pudimos reconectar.</b><p>'+esc(e.message)+'</p><button type="button" onclick="kingoDibujoRetry()">Reintentar</button></div>');}
      return;
    }
    let saved=null;try{saved=localStorage.getItem(KEY);}catch(e){}
    if(saved){
      roomId=saved;
      try{await openRoom(saved);return;}
      catch(e){
        if(root())root().innerHTML=shell('<div class="kgd-error"><b>No pudimos reconectar con tu sala guardada.</b><p>'+esc(e.message)+'</p><button type="button" onclick="kingoDibujoRetry()">Reintentar conexión</button><button type="button" class="sec" onclick="kingoDibujoSalir()">Volver a Sala de Juegos</button></div>');
        return;
      }
    }
    renderLobby();
  }
  async function create(){
    try{
      const max=Number($('#kgd-max',root())?.value||12),duration=Number($('#kgd-duration',root())?.value||90);
      const result=await rpc('kingo_dibujo_crear_sala',{...creds(),p_max_jugadores:max,p_duracion_segundos:duration});
      state=null;lastSignature='';await openRoom(result.id);signal();
    }catch(e){if(roomId)root().innerHTML=shell('<div class="kgd-error"><b>La sala se creó, pero no pudimos abrirla.</b><p>'+esc(e.message)+'</p><button type="button" onclick="kingoDibujoRetry()">Reintentar conexión</button><button type="button" class="sec" onclick="kingoDibujoSalir()">Volver</button></div>');else renderLobby(e.message||'No se pudo crear la sala.');}
  }
  async function join(){
    const code=String($('#kgd-code',root())?.value||'').trim().toUpperCase();
    if(!/^[A-F0-9]{6}$/.test(code)){renderLobby('Escribe el código de seis caracteres de la sala.');return;}
    try{
      const result=await rpc('kingo_dibujo_unirse_sala',{...creds(),p_codigo:code});
      state=null;lastSignature='';await openRoom(result.id);signal();
    }catch(e){if(roomId)root().innerHTML=shell('<div class="kgd-error"><b>No pudimos abrir la sala.</b><p>'+esc(e.message)+'</p><button type="button" onclick="kingoDibujoRetry()">Reintentar conexión</button><button type="button" class="sec" onclick="kingoDibujoSalir()">Volver</button></div>');else renderLobby(e.message||'No se pudo ingresar a la sala.');}
  }
  async function start(){
    try{state=await rpc('kingo_dibujo_iniciar',{...creds(),p_sala:roomId});signal();renderState(true);}
    catch(e){alert(e.message||'No se pudo iniciar la partida.');}
  }
  function chooseColor(c){
    if(!/^#[0-9a-fA-F]{6}$/.test(c))return;color=c;
    root()?.querySelectorAll('.kgd-color').forEach(b=>b.classList.toggle('on',b.getAttribute('aria-label')==='Color '+c));
  }
  function setBrush(n){brushSize=Math.max(2,Math.min(18,Number(n)||5));}
  function undo(){
    strokes.pop();drawStrokes($('#kgd-canvas',root()),strokes);scheduleDraft();
  }
  function clearDrawing(){
    if(!strokes.length)return;
    if(!confirm('¿Quieres borrar todo el dibujo?'))return;
    strokes=[];drawStrokes($('#kgd-canvas',root()),strokes);scheduleDraft();
  }
  async function copyCode(){
    const code=state?.room?.code;if(!code)return;
    try{await navigator.clipboard.writeText(code);alert('Código copiado: '+code);}
    catch(e){alert('Código de la sala: '+code);}
  }
  function leave(){
    pause();roomId=null;state=null;setRoomId(null);strokes=[];activeTurnKey='';lastSignature='';renderLobby();
  }
  async function retry(){if(roomId){try{await openRoom(roomId);}catch(e){if(root())root().innerHTML=shell('<div class="kgd-error"><b>No pudimos reconectar.</b><p>'+esc(e.message)+'</p><button type="button" onclick="kingoDibujoRetry()">Reintentar</button><button type="button" class="sec" onclick="kingoDibujoSalir()">Volver</button></div>');}}else renderLobby();}
  function boot(){
    window.kingoDibujoIsActive=()=>!!(roomId&&state?.room?.status==='jugando'&&!paused);
    window.kingoDibujoInit=init;
    window.kingoDibujoPause=pause;
    window.kingoDibujoCrear=create;
    window.kingoDibujoUnirse=join;
    window.kingoDibujoIniciar=start;
    window.kingoDibujoEnviar=sendTurn;
    window.kingoDibujoColor=chooseColor;
    window.kingoDibujoBrush=setBrush;
    window.kingoDibujoUndo=undo;
    window.kingoDibujoClear=clearDrawing;
    window.kingoDibujoCopiar=copyCode;
    window.kingoDibujoSalir=leave;
    window.kingoDibujoRetry=retry;
  }
  boot();
})();