/* Reto de Mecanografía · extensión de Sala de juegos */
(function(){
  const $=id=>document.getElementById(id);
  const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  let userState=null, activeSession=null, clock=null, adminState=null, editPhraseId=null;
  const ctx=()=>window.getSalaJuegosContext?.();
  const rpc=(name,args)=>window.rpc(name,args);
  function userPanel(){
    const s=userState||{};
    return `
    <section class="card" id="typing-game" style="border:1px solid #b9d8ed;background:linear-gradient(145deg,#f2f9ff,#fff)">
      <div class="row" style="align-items:center"><div><div class="mute">SALA DE JUEGOS · JUEGO 02</div><h2 style="margin:4px 0;color:#174c72">⌨️ Reto de Mecanografía</h2><p class="mute" style="margin:0">Escribe la oración lo más rápido y correctamente que puedas.</p></div><div style="font-size:2.5rem">⚡</div></div>
      <div class="stats" style="margin-top:14px">
        <div><b id="mg-today">${Number(s.sessions_today)||0}</b><span>Sesiones de hoy</span></div>
        <div><b id="mg-left">${Number(s.sessions_remaining)||0}</b><span>Sesiones disponibles</span></div>
        <div><b id="mg-points">${Number(s.points_total)||0}</b><span>Puntos acumulados</span></div>
        <div><b>30</b><span>Máximo diario</span></div>
      </div>
      <div id="mg-stage" style="margin-top:14px;padding:16px;border-radius:13px;background:#fff;border:1px solid #dce8f1">
        <div class="row"><b>¿Listo para escribir?</b><span class="tag" id="mg-counter">${Number(s.sessions_remaining)||0} sesiones restantes</span></div>
        <p class="mute">Cada oración completada cuenta como una sesión. La velocidad se calcula automáticamente y los puntos se suman al ranking.</p>
        <button type="button" id="mg-start" onclick="mecanografiaStart()" ${Number(s.sessions_remaining)<=0?'disabled':''}>▶ Iniciar sesión</button>
      </div>
      <p id="mg-feedback" class="mute" aria-live="polite" style="margin:10px 2px 0"></p>
      <div class="mute" style="margin-top:12px;font-size:.85rem">Recompensas: rápida (desde ${Number(s.fast_ppm)||35} PPM) = ${Number(s.fast_points??10)} puntos · media (desde ${Number(s.medium_ppm)||20} PPM) = ${Number(s.medium_points??5)} puntos · lenta = ${Number(s.slow_points??1)} punto(s).</div>
    </section>`;
  }
  async function loadUser(){
    const c=ctx();if(!c?.S?.ced)return;
    userState=await rpc('mecanografia_usuario_estado',{p_ced:c.S.ced,p_clave:c.S.clave});
    const host=$('typing-game');if(host)host.outerHTML=userPanel();
  }
  function ensureTypingStyles(){
    if($('mg-typing-styles'))return;
    const style=document.createElement('style');style.id='mg-typing-styles';
    style.textContent=`
      .mg-phrase-display{font-size:1.22rem;line-height:1.9;font-weight:750;letter-spacing:.01em;background:#f1f7fb;color:#334155;padding:18px;border-radius:12px;margin:12px 0;border:1px solid #dce8f1;white-space:pre-wrap;overflow-wrap:anywhere}
      .mg-phrase-display .mg-pending{color:#64748b}
      .mg-phrase-display .mg-correct{color:#126b43;background:#d9f7e7;border-radius:3px}
      .mg-phrase-display .mg-wrong{color:#a51d2d;background:#ffe0e3;border-radius:3px;text-decoration:underline;text-decoration-color:#d33}
      .mg-phrase-display .mg-caret{display:inline-block;width:2px;height:1.15em;vertical-align:-.18em;background:#174c72;margin:0 1px;animation:mgCaret 1s steps(2,start) infinite}
      #mg-stage{overflow-anchor:none;scroll-margin:0}
      #mg-input{display:block;box-sizing:border-box;height:96px;min-height:96px;max-height:96px;overflow-y:auto;resize:none;overscroll-behavior:contain;scrollbar-gutter:stable}
      @keyframes mgCaret{to{visibility:hidden}}
      @media(prefers-reduced-motion:reduce){.mg-phrase-display .mg-caret{animation:none}}
    `;
    document.head.appendChild(style);
  }
  function renderPhrase(phrase,typed,caretPosition){
    const target=String(phrase??''),value=String(typed??'');let html='';
    const caret=Math.max(0,Math.min(Number.isInteger(caretPosition)?caretPosition:value.length,target.length));
    for(let i=0;i<target.length;i++){
      if(caret===i)html+='<span class="mg-caret" aria-hidden="true"></span>';
      const ch=target[i],typedChar=value[i],cls=i>=value.length?'mg-pending':(typedChar?.toLocaleLowerCase()===ch.toLocaleLowerCase()?'mg-correct':'mg-wrong');
      html+=`<span class="${cls}">${esc(ch)}</span>`;
    }
    if(caret===target.length)html+='<span class="mg-caret" aria-hidden="true"></span>';
    if(value.length>target.length)html+=`<span class="mg-wrong">${esc(value.slice(target.length))}</span>`;
    return html;
  }
  function updatePhraseHighlight(phrase,typed,caret){const el=$('mg-phrase-display');if(el)el.innerHTML=renderPhrase(phrase,typed,caret);}
  function renderSession(data){
    ensureTypingStyles();
    activeSession=data;
    const stage=$('mg-stage');if(!stage)return;
    stage.innerHTML=`
      <div class="row"><b>✍️ Escribe esta oración</b><span class="tag" id="mg-clock">00:00</span></div>
      <div id="mg-phrase-display" class="mg-phrase-display" aria-label="Oración de referencia">${renderPhrase(data.phrase,'')}</div>
      <label for="mg-input">Tu respuesta</label>
      <textarea id="mg-input" rows="3" maxlength="1200" placeholder="Comienza a escribir aquí…" style="width:100%;font-size:1rem;height:96px;min-height:96px;max-height:96px;resize:none;overflow-y:auto;overscroll-behavior:contain" autocomplete="off" autocapitalize="off" spellcheck="false"></textarea>
      <div class="row" style="margin-top:10px"><span class="mute">${Number(data.words)} palabras · Presiona Enter para guardar</span><button type="button" id="mg-submit" onclick="mecanografiaFinish()">Guardar oración (Enter)</button></div>
      <p class="mute" style="margin:8px 0 0">Los errores de tildes o signos se mostrarán como advertencia y descuentan 1 punto. Los errores en las palabras sí afectan la puntuación.</p>`;
    const input=$('mg-input');
    const syncHighlight=()=>updatePhraseHighlight(data.phrase,input.value,input.selectionStart);
    input?.addEventListener('input',syncHighlight);
    input?.addEventListener('keyup',syncHighlight);
    input?.addEventListener('click',syncHighlight);
    input?.addEventListener('select',syncHighlight);
    // Evita que la oración se copie o se pegue para simular una velocidad de escritura.
    // La restricción se limita al área de este reto; no afecta el portapapeles fuera del juego.
    const blockClipboard=event=>{
      event.preventDefault();
      feedback('En Mecanografía no está permitido copiar, cortar ni pegar texto. Escribe la oración manualmente.',true);
    };
    ['paste','copy','cut','drop'].forEach(type=>input?.addEventListener(type,blockClipboard));
    input?.addEventListener('contextmenu',event=>{event.preventDefault();feedback('Usa el teclado para escribir la oración; copiar y pegar está deshabilitado en este reto.',true);});
    input?.addEventListener('keydown',event=>{
      const key=String(event.key||'').toLowerCase();
      if((event.ctrlKey||event.metaKey)&&['c','v','x','insert'].includes(key)){blockClipboard(event);return;}
      if(event.key==='Enter'&&!event.shiftKey){event.preventDefault();finish();}
    });
    const phraseDisplay=$('mg-phrase-display');
    ['copy','cut','contextmenu','dragstart'].forEach(type=>phraseDisplay?.addEventListener(type,event=>{
      event.preventDefault();
      feedback('No está permitido copiar el texto de referencia. Escribe la oración manualmente.',true);
    }));
    try{input?.focus({preventScroll:true});}catch(_){input?.focus();}
    const started=Date.parse(data.started_at)||Date.now();
    if(clock)clearInterval(clock);
    clock=setInterval(()=>{const el=$('mg-clock');if(!el)return;const n=Math.floor((Date.now()-started)/1000);el.textContent=String(Math.floor(n/60)).padStart(2,'0')+':'+String(n%60).padStart(2,'0');},250);
  }
  async function start(){
    const c=ctx(),btn=$('mg-start');if(!c?.S?.ced)return;
    if(btn){btn.disabled=true;btn.textContent='Preparando oración…';}
    try{const data=await rpc('mecanografia_iniciar_sesion',{p_ced:c.S.ced,p_clave:c.S.clave});renderSession(data);}
    catch(e){if(btn){btn.disabled=false;btn.textContent='▶ Iniciar sesión';}feedback(e.message,true);await loadUser();}
  }
  function feedback(msg,error){
    const el=$('mg-feedback');if(el){el.textContent=msg;el.style.color=error?'#a33227':'#18734b';}
  }
  function updateUserStats(result){
    userState=userState||{};
    userState.sessions_today=Number(result.sessions_today)||0;
    userState.sessions_remaining=Number(result.sessions_remaining)||0;
    userState.points_total=(Number(userState.points_total)||0)+(Number(result.points_earned)||0);
    const today=$('mg-today'),left=$('mg-left'),points=$('mg-points'),counter=$('mg-counter');
    if(today)today.textContent=String(userState.sessions_today);
    if(left)left.textContent=String(userState.sessions_remaining);
    if(points)points.textContent=String(userState.points_total);
    if(counter)counter.textContent=userState.sessions_remaining+' sesiones restantes';
  }
  async function finish(){
    if(!activeSession)return;
    const c=ctx(),input=$('mg-input'),btn=$('mg-submit');
    if(!input?.value.trim()){feedback('Escribe la oración antes de completarla.',true);input?.focus();return;}
    if(btn){btn.disabled=true;btn.textContent='Validando…';}
    try{
      const result=await rpc('mecanografia_finalizar_sesion',{p_ced:c.S.ced,p_clave:c.S.clave,p_sesion:activeSession.session_id,p_texto:input.value});
      if(clock)clearInterval(clock);clock=null;activeSession=null;
      const stage=$('mg-stage');
      const label=result.speed==='rapida'?'Rápida':result.speed==='media'?'Media':'Lenta';
      const base=Number(result.base_points)||0;
      const wordErrors=Number(result.word_errors)||0;
      const letterErrors=Number(result.letter_errors)||0;
      const spaceErrors=Number(result.space_errors)||0;
      const wordDeduction=Number(result.word_deduction)||0;
      const letterDeduction=letterErrors*5;
      const spaceDeduction=spaceErrors*5;
      const punctuationDeduction=Number(result.punctuation_deduction)||0;
      const deductions=Number(result.total_deductions)||0;
      const earned=Number(result.points_earned)||0;
      const warning=deductions>0;
      const letterLabel=letterErrors===1?'palabra con error de letras':'palabras con errores de letras';
      const wordDetail=letterErrors
        ? '<div class="mg-result-line"><span>✍️ '+letterErrors+' '+letterLabel+' × 5 puntos</span><b class="mg-negative">−'+letterDeduction+'</b></div>'
        : '<div class="mg-result-line"><span>✅ Sin errores de letras o escritura</span><b class="mg-positive">−0</b></div>';
      const spaceDetail=spaceErrors
        ? '<div class="mg-result-line"><span>↔️ '+spaceErrors+' espacios incorrectos × 5 puntos</span><b class="mg-negative">−'+spaceDeduction+'</b></div>'
        : '<div class="mg-result-line"><span>✅ Espacios correctos</span><b class="mg-positive">−0</b></div>';
      const punctuationDetail=punctuationDeduction
        ? '<div class="mg-result-line"><span>🔤 Error de puntuación en la oración</span><b class="mg-negative">−1</b></div>'
        : '<div class="mg-result-line"><span>✅ Puntuación correcta</span><b class="mg-positive">−0</b></div>';
      const heading=warning?'¡Revisa tus errores!':'¡Excelente trabajo!';
      if(stage)stage.innerHTML=`
        <style>
          .mg-result-card{padding:16px;border:1px solid #d8e6ef;border-radius:15px;background:linear-gradient(145deg,#f5faff,#fff);text-align:left}
          .mg-result-top{text-align:center;padding:8px 4px 16px}
          .mg-result-score{font-size:2.35rem;font-weight:900;line-height:1.15;color:#18734b}
          .mg-result-line{display:flex;justify-content:space-between;gap:12px;align-items:center;padding:11px 12px;margin:7px 0;border-radius:10px;background:#f4f7fa}
          .mg-negative{color:#b42332;font-size:1.05rem}.mg-positive{color:#18734b}
          .mg-result-total{display:flex;justify-content:space-between;align-items:center;padding:14px 12px;margin-top:12px;border-radius:12px;background:#e7f7ed;font-weight:800}
          .mg-result-total strong{font-size:1.5rem;color:#126b43}
          .mg-result-note{font-size:.85rem;color:#8a5200;background:#fff6df;border-radius:9px;padding:9px 11px}
        </style>
        <div class="mg-result-card">
          <div class="mg-result-top">
            <div style="font-size:2.5rem">${warning?'🎯':'🏆'}</div>
            <h3 style="margin:5px 0 8px">${heading}</h3>
            <div class="mg-result-score">+${earned}</div>
            <b style="color:#18734b">PUNTOS KINGO GANADOS</b>
            <p class="mute" style="margin:7px 0 0">Velocidad ${label} · ${Number(result.ppm).toFixed(1)} palabras por minuto</p>
          </div>
          <div style="border-top:1px solid #dce8f1;padding-top:12px">
            <div class="mg-result-line"><span>⚡ Puntos por velocidad</span><b class="mg-positive">+${base}</b></div>
            ${wordDetail}
            ${spaceDetail}
            ${punctuationDetail}
            <div class="mg-result-line" style="background:#fff0f0"><b>Descuentos totales</b><b class="mg-negative">−${deductions}</b></div>
            <div class="mg-result-total"><span>TOTAL NETO GANADO</span><strong>+${earned}</strong></div>
          </div>
          <p class="mute" style="font-size:.83rem;margin:12px 2px 4px">Los errores de puntuación descuentan solo 1 punto por toda la oración. Cada palabra afectada por letras, escritura o espacios descuenta 5 puntos.</p>
          <p class="mute" style="font-size:.82rem">Sesión ${result.sessions_today} de 30 · Te quedan ${result.sessions_remaining}</p>
          <button type="button" style="width:100%;margin-top:8px" onclick="mecanografiaStart()" ${result.sessions_remaining<=0?'disabled':''}>Siguiente oración</button>
        </div>`;
      feedback(warning?'Sesión guardada. Revisa el desglose para ver los puntos descontados.':'¡Perfecto! No tuviste penalizaciones y tus puntos ya fueron sumados.',warning);
      updateUserStats(result);
    }catch(e){feedback(e.message,true);if(btn){btn.disabled=false;btn.textContent='Guardar oración (Enter)';}}
  }
  function adminPanel(){
    const a=adminState||{},c=a.config||{},phrases=a.phrases||[];
    return `
    <section class="card" id="mg-admin-panel">
      <p class="mute">Administra las oraciones, los rangos de velocidad, los puntos y el límite diario de sesiones.</p>
      <h3>Configuración de velocidad y recompensas</h3>
      <div class="row" style="align-items:flex-end;flex-wrap:wrap">
        <div><label>Rápida desde (PPM)</label><input id="mg-fast-ppm" type="number" min="2" value="${c.ppm_rapida??35}"></div>
        <div><label>Media desde (PPM)</label><input id="mg-medium-ppm" type="number" min="1" value="${c.ppm_media??20}"></div>
        <div><label>Puntos rápida</label><input id="mg-fast-points" type="number" min="0" max="1000" value="${c.puntos_rapida??10}"></div>
        <div><label>Puntos media</label><input id="mg-medium-points" type="number" min="0" max="1000" value="${c.puntos_media??5}"></div>
        <div><label>Puntos lenta</label><input id="mg-slow-points" type="number" min="0" max="1000" value="${c.puntos_lenta??1}"></div>
        
        <button type="button" onclick="mecanografiaAdminSaveConfig()">Guardar configuración</button>
      </div>
      <hr>
      <h3>${editPhraseId?'Editar oración':'Agregar oración'}</h3>
      <input id="mg-phrase-id" type="hidden" value="${editPhraseId||''}">
      <label>Oración (máximo 1.000 caracteres)</label><textarea id="mg-phrase-text" rows="3" maxlength="1000" placeholder="Escribe aquí la oración que verán los usuarios…"></textarea>
      <div class="row" style="align-items:flex-end"><div><label>Orden</label><input id="mg-phrase-order" type="number" min="1" value="${phrases.length+1}"></div><button type="button" onclick="mecanografiaAdminSavePhrase()">Guardar oración</button><button type="button" class="sec" onclick="mecanografiaAdminResetPhrase()">Limpiar</button></div>
      <hr><b>Oraciones registradas (${phrases.length})</b>
      ${phrases.length?phrases.map(p=>`<div style="padding:10px 0;border-bottom:1px solid var(--line)"><div class="row"><b>Orden ${p.order} · ${p.active?'Activa':'Inactiva'}</b><span class="row"><button type="button" class="sec" onclick="mecanografiaAdminEditPhrase('${p.id}')">Editar</button><button type="button" class="sec" onclick="mecanografiaAdminTogglePhrase('${p.id}',${!p.active})">${p.active?'Desactivar':'Activar'}</button></span></div><div class="mute" style="white-space:pre-wrap">${esc(p.phrase)}</div></div>`).join(''):'<p class="mute">Aún no hay oraciones. Agrega al menos una para habilitar el juego.</p>'}
    </section>`;
  }
  async function loadAdmin(){
    const c=ctx();if(!c?.S?.a)return;
    adminState=await rpc('mecanografia_admin_estado',{p_admin:c.S.clave});
    const host=$('sj-admin-typing');if(!host)return;
    const old=$('mg-admin-panel');if(old)old.outerHTML=adminPanel();else host.insertAdjacentHTML('beforeend',adminPanel());
    if(editPhraseId){const p=(adminState.phrases||[]).find(x=>x.id===editPhraseId);if(p){$('mg-phrase-id').value=p.id;$('mg-phrase-text').value=p.phrase;$('mg-phrase-order').value=p.order;}}
  }
  async function saveConfig(){
    const c=ctx(),v=id=>Number($(id)?.value);
    try{await rpc('mecanografia_admin_config_guardar',{p_admin:c.S.clave,p_ppm_rapida:v('mg-fast-ppm'),p_ppm_media:v('mg-medium-ppm'),p_puntos_rapida:v('mg-fast-points'),p_puntos_media:v('mg-medium-points'),p_puntos_lenta:v('mg-slow-points')});await loadAdmin();alert('Configuración del Reto de Mecanografía actualizada.');}
    catch(e){alert(e.message);}
  }
  async function savePhrase(){
    const c=ctx(),id=$('mg-phrase-id')?.value||null,phrase=$('mg-phrase-text')?.value||'',order=Number($('mg-phrase-order')?.value);
    if(!phrase.trim()){alert('Escribe una oración.');return;}
    try{await rpc('mecanografia_admin_frase_guardar',{p_admin:c.S.clave,p_id:id,p_frase:phrase,p_orden:order,p_activa:true});editPhraseId=null;await loadAdmin();alert('Oración guardada.');}
    catch(e){alert(e.message);}
  }
  function editPhrase(id){const p=(adminState?.phrases||[]).find(x=>x.id===id);if(!p)return;editPhraseId=id;$('mg-phrase-id').value=id;$('mg-phrase-text').value=p.phrase;$('mg-phrase-order').value=p.order;$('mg-phrase-text').focus();}
  async function togglePhrase(id,active){const p=(adminState?.phrases||[]).find(x=>x.id===id);if(!p)return;const c=ctx();try{await rpc('mecanografia_admin_frase_guardar',{p_admin:c.S.clave,p_id:id,p_frase:p.phrase,p_orden:p.order,p_activa:active});await loadAdmin();}catch(e){alert(e.message);}}
  function resetPhrase(){editPhraseId=null;const id=$('mg-phrase-id');if(id)id.value='';const t=$('mg-phrase-text');if(t)t.value='';const o=$('mg-phrase-order');if(o)o.value=String((adminState?.phrases||[]).length+1);}
  const validGames=['flappybird','typing','puzzle','stop','million','papa','surf'];
  // La Sala de juegos siempre inicia en el menú. La selección vive en memoria
  // mientras el usuario permanece en KinGo y no fuerza un juego al entrar.
  let selectedGame=null;
  // La sincronización de fondo no debe reconstruir el DOM mientras un juego está visible.
  // Esto evita reiniciar cualquier juego seleccionado.
  const previousGameActivity=window.salaJuegosIsActive;
  window.salaJuegosIsActive=()=>{
    const panel=document.getElementById('sj-game-'+selectedGame);
    const selectedPanelVisible=!!panel&&panel.style.display!=='none'&&panel.getClientRects().length>0;
    return selectedPanelVisible||!!previousGameActivity?.();
  };
  function showGame(game){
    if(!validGames.includes(game))return;
    const nextGame=game;
    const changed=nextGame!==selectedGame;selectedGame=nextGame;
    const panels={flappybird:$('sj-game-flappybird'),typing:$('sj-game-typing'),puzzle:$('sj-game-puzzle'),stop:$('sj-game-stop'),million:$('sj-game-million'),papa:$('sj-game-papa'),surf:$('sj-game-surf')};
    Object.entries(panels).forEach(([id,el])=>{if(el)el.style.display=selectedGame===id?'':'none';});
    document.querySelectorAll('[data-sj-game]').forEach(btn=>{
      const active=btn.getAttribute('data-sj-game')===selectedGame;
      btn.setAttribute('aria-pressed',active?'true':'false');
      btn.style.background=active?'#174c72':'#fff';
      btn.style.color=active?'#fff':'#174c72';
      btn.style.border=active?'2px solid #174c72':'2px solid #c6d9e7';
      btn.style.boxShadow=active?'0 4px 12px rgba(23,76,114,.18)':'none';
    });
    if(selectedGame==='typing'&&changed)loadUser().catch(e=>feedback('No se pudo cargar el reto: '+e.message,true));
    if(selectedGame==='puzzle'&&changed)window.rompecabezasLoadUser?.();
    if(selectedGame==='stop'&&changed)window.kingoStopLoad?.();
    if(selectedGame==='million'&&changed)window.kingoMillionUserInit?.();
    if(changed&&selectedGame==='papa')window.papaCalienteInit?.();
    if(changed&&selectedGame==='surf')window.surfKingoInit?.();
    if(changed&&nextGame!=='papa'&&window.papaCalienteCleanup)window.papaCalienteCleanup();
    if(changed&&nextGame!=='surf'&&window.surfKingoCleanup)window.surfKingoCleanup();

  }
  const oldUserHtml=window.salaJuegosHtml;
  if(oldUserHtml)window.salaJuegosHtml=function(){
    const active=selectedGame;
    const btn=(id,icon,title,desc)=>'<button type="button" data-sj-game="'+id+'" aria-pressed="'+(active===id?'true':'false')+'" onclick="mecanografiaShowGame(\''+id+'\')" style="min-height:92px;white-space:normal;border-radius:14px;padding:12px;background:'+(active===id?'#174c72':'#fff')+';color:'+(active===id?'#fff':'#174c72')+';border:2px solid '+(active===id?'#174c72':'#c6d9e7')+';display:flex;flex-direction:column;align-items:center;justify-content:center;gap:5px"><span style="font-size:1.8rem">'+icon+'</span><b>'+title+'</b><small style="font-weight:400;opacity:.9">'+desc+'</small></button>';
    const panel=(id,html)=>'<div id="sj-game-'+id+'" style="display:'+(active===id?'':'none')+'">'+html+'</div>';
    return '<section class="card" style="padding:16px;margin-bottom:16px;border:1px solid #d5e3ec;background:linear-gradient(135deg,#f8fbfd,#edf5fa)">'+
      '<div class="row" style="align-items:center;justify-content:space-between;margin-bottom:12px"><h2 style="margin:0;color:#174c72">🎮 Sala de juegos</h2><span class="tag">'+(active?'Juego seleccionado':'Selecciona un juego')+'</span></div>'+
      '<p class="mute" style="margin:0 0 14px">Elige una opción para comenzar. Puedes cambiar de juego desde este mismo menú cuando quieras.</p>'+
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(145px,1fr));gap:12px">'+
      btn('flappybird','🐤','Flappy Bird','Vuela y supera tu récord')+
      btn('typing','⌨️','Reto de Mecanografía','Escribe y gana puntos')+
      btn('puzzle','🧩','Rompecabezas','Arma imágenes y gana puntos')+
      btn('stop','🛑','STOP','Juega en equipo y suma puntos')+
      btn('million','💡','La pregunta del millón','Resuelve el acertijo y gana el premio')+
      btn('papa','🥔','Papa Caliente','Pasa la papa antes de que se acabe el tiempo')+
      btn('surf','🏄','Surf KINGO','Surfea y supera tu récord')+
      '</div></section>'+
      panel('flappybird',oldUserHtml().replace('id="sj-game-flappybird"','id="sj-game-flappy-content"'))+
      panel('typing',userPanel())+
      panel('puzzle','<section class="card" id="rp-root"><p class="mute">Selecciona Rompecabezas para cargar los niveles.</p></section>')+
      panel('stop','<section class="card" id="stop-root"><p class="mute">Cargando STOP…</p></section>')+
      panel('million',window.kingoMillionUserHtml?.()||'<section class="card">La pregunta del millón no está disponible.</section>')+
      panel('papa',window.papaCalienteHtml?.()||'<section class="card">Papa Caliente no está disponible.</section>')+
      panel('surf',window.surfKingoHtml?.()||'<section class="card">Surf KINGO no está disponible.</section>');
  };
  const oldUserInit=window.salaJuegosInit;
  if(oldUserInit)window.salaJuegosInit=async function(){await oldUserInit();if(selectedGame==='stop')await window.kingoStopLoad?.();if(selectedGame==='papa')await window.papaCalienteInit?.();if(selectedGame==='surf')await window.surfKingoInit?.();};
  window.mecanografiaAdminInit=loadAdmin;
  Object.assign(window,{mecanografiaStart:start,mecanografiaFinish:finish,mecanografiaAdminSaveConfig:saveConfig,mecanografiaAdminSavePhrase:savePhrase,mecanografiaAdminEditPhrase:editPhrase,mecanografiaAdminTogglePhrase:togglePhrase,mecanografiaAdminResetPhrase:resetPhrase,mecanografiaShowGame:showGame});
})();