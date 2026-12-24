/* Sala de juegos · Flappy Bird */
(function(){
  const $ = id => document.getElementById(id);
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  let userState=null, userStateCed=null, adminState=null, selectedBird=null;
  let canvas=null, ctx=null, raf=0, sessionId=null, game=null, savePending=false;
  let soundEnabled=true, audioCtx=null, pipeTopImage=null, pipeBottomImage=null;
  window.salaJuegosIsActive=()=>!!(game&&(game.running||game.finishing));

  function context(){ return window.getSalaJuegosContext ? window.getSalaJuegosContext() : null; }
  function userHtml(){
    const r=userState||{};
    return `
    <section id="sj-game-flappybird">
    <div class="card" style="background:linear-gradient(130deg,#153a57,#176b70);color:#fff;border:0;padding:22px">
      <div class="row"><div><div style="font-size:.8rem;letter-spacing:.12em;text-transform:uppercase;opacity:.8">Sala de juegos · Juego 01</div><h2 style="font-size:1.8rem;margin:4px 0;color:#fff">🐤 Flappy Bird</h2><p style="margin:0;color:#d8f3f0">¡Vuela entre las tuberías y supera tu última partida!</p></div><div style="font-size:3rem">🏆</div></div>
    </div>
    <div class="stats">
      <div><b id="sj-best">${Number(r.record)||0}</b><span>Tu récord</span></div>
      <div><b id="sj-last">${Number(r.last_score)||0}</b><span>Última partida</span></div>
      <div><b id="sj-points">${Number(r.points_total)||0}</b><span>Puntos ganados</span></div>
      <div><b id="sj-runs">${Number(r.sessions)||0}</b><span>Partidas</span></div>
    </div>
    <div class="card">
      <div class="row" style="align-items:flex-start">
        <div><b>Personaliza tu pájaro</b><p class="mute" style="margin:3px 0 8px">Escoge una imagen oficial del catálogo. Desbloquearás nuevas opciones al superar los niveles definidos por el administrador.</p></div>
      </div>
      <div class="row" style="align-items:flex-end">
        <div style="flex:1;min-width:190px"><label for="sj-bird-select">Pájaros disponibles</label><select id="sj-bird-select" onchange="salaJuegosSelectBird(this.value)"><option value="">Pájaro clásico</option></select></div>
        
      </div>
      <div class="row"><span class="mute" id="sj-bird-status">Solo puedes elegir pájaros oficiales desbloqueados.</span><button class="sec" id="sj-sound-toggle" type="button" onclick="salaJuegosToggleSound()">🔊 Sonidos activados</button></div><div id="sj-level-progress" style="margin-top:10px"></div>
    </div>
    <div class="card" style="padding:12px">
      <div class="row" style="padding:2px 4px 10px"><b>Tu partida</b><span class="tag" id="sj-record-inline">Récord: ${Number(r.record)||0}</span></div>
      <div style="position:relative;background:#b9e6ed;border-radius:12px;overflow:hidden">
        <canvas id="sj-canvas" width="720" height="420" aria-label="Juego Flappy Bird. Usa el botón izquierdo del mouse o la tecla S para volar." style="display:block;width:100%;height:auto;touch-action:manipulation"></canvas>
        <div id="sj-overlay" style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;text-align:center;padding:24px;background:rgba(9,37,56,.2);pointer-events:none">
          <div style="background:rgba(255,255,255,.94);color:#17364b;padding:18px 24px;border-radius:16px;max-width:330px;box-shadow:0 8px 24px rgba(0,0,0,.15)">
            <div style="font-size:2rem">🐤</div><b>¿Listo para volar?</b><div style="font-size:.9rem;margin-top:4px">Evita las tuberías y consigue la mayor puntuación posible.</div>
          </div>
        </div>
      </div>
      <div class="row" style="padding:12px 4px 2px">
        <span class="mute">Control: clic / S para volar · P para pausar o continuar</span>
        <div class="row" style="gap:6px"><button id="sj-pause" class="sec" type="button" onclick="salaJuegosPauseToggle()" disabled>⏸ Pausar (P)</button><button id="sj-start" type="button" onclick="salaJuegosStart()">▶ Jugar</button></div>
      </div>
      <p id="sj-message" class="mute" aria-live="polite" style="margin:8px 4px 2px">Cada vez que superes el puntaje de tu partida anterior ganas ${Number(r.points_per_record ?? 2)} puntos. Máximo: 100 puntos de recompensa al día.</p>
    </div>
    <div class="card"><b>Cómo se juega</b><ol class="mute" style="margin:8px 0 0;padding-left:20px"><li>Pulsa <b>Jugar</b> para iniciar.</li><li>Haz clic sobre el área del juego o pulsa la tecla <b>S</b> para dar impulso.</li><li>Pasa entre las tuberías sin tocarlas.</li><li>Tu primera partida establece el puntaje de referencia inicial. Cada vez que superes el puntaje de la partida inmediatamente anterior, ganas los puntos configurados por el administrador.</li></ol></div>
    </section>`;
  }
  function adminHtml(){
    return `<div id="sj-admin-content">
      <div class="card" style="padding:14px;margin-bottom:14px">
        <div style="display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap">
          <div><h2 style="margin:0;color:#174c72">Administración de juegos</h2><p class="mute" style="margin:4px 0 0">Selecciona un juego para abrir sus opciones de administración.</p></div>
          <span class="tag">Menú de juegos</span>
        </div>
        <nav aria-label="Secciones de administración de juegos" style="display:flex;gap:8px;flex-wrap:wrap;margin-top:12px">
          <button type="button" class="sec" data-sj-admin-tab="flappy" aria-pressed="false" onclick="salaJuegosAdminSelect('flappy')"><span>🐦</span> Flappy Bird</button>
          <button type="button" class="sec" data-sj-admin-tab="typing" aria-pressed="false" onclick="salaJuegosAdminSelect('typing')"><span>⌨️</span> Mecanografía</button>
          <button type="button" class="sec" data-sj-admin-tab="puzzle" aria-pressed="false" onclick="salaJuegosAdminSelect('puzzle')"><span>🧩</span> Rompecabezas</button>
          <button type="button" class="sec" data-sj-admin-tab="million" aria-pressed="false" onclick="salaJuegosAdminSelect('million')"><span>💡</span> La pregunta del millón</button>
          <button type="button" class="sec" data-sj-admin-tab="stop" aria-pressed="false" onclick="salaJuegosAdminSelect('stop')"><span>🛑</span> STOP</button>
          <button type="button" class="sec" data-sj-admin-tab="papa" aria-pressed="false" onclick="salaJuegosAdminSelect('papa')"><span>🥔</span> Papa Caliente</button>
          <button type="button" class="sec" data-sj-admin-tab="guitar" aria-pressed="false" onclick="salaJuegosAdminSelect('guitar')"><span>🎸</span> Guitar KINGO</button>
        </nav>
      </div>
      <section id="sj-admin-flappy" style="display:none"></section>
      <section id="sj-admin-typing" style="display:none"></section>
      <section id="sj-admin-puzzle" style="display:none"></section>
      <section id="sj-admin-million" style="display:none"></section>
      <section id="sj-admin-stop" style="display:none"></section>
      <section id="sj-admin-papa" style="display:none"></section>
      <section id="sj-admin-guitar" style="display:none"></section>
    </div>`;
  }
  function adminContent(){
    const a=adminState||{birds:[],levels:[],records:[],points_per_record:2};
    return `
    <div class="card">
      <h3 style="margin-top:0">Recompensas</h3>
      <p class="mute">Define cuántos puntos recibe una persona cada vez que supera el puntaje de su partida inmediatamente anterior. La primera partida establece la referencia inicial y no entrega puntos.</p>
      <div class="row" style="align-items:flex-end"><div style="width:180px"><label for="sj-admin-points">Puntos por superar partida anterior</label><input id="sj-admin-points" type="number" min="0" max="1000" value="${Number(a.points_per_record)||0}"></div><button type="button" onclick="salaJuegosSavePoints()">Guardar puntos</button></div>
      <hr style="border:0;border-top:1px solid var(--line);margin:16px 0">
      <p class="mute">Bono único que recibe cada usuario al completar todos los niveles activos de Flappy Bird. Se entrega una sola vez, incluso si repite niveles.</p>
      <div class="row" style="align-items:flex-end"><div style="width:220px"><label for="sj-admin-completion-bonus">Puntos por completar todos los niveles</label><input id="sj-admin-completion-bonus" type="number" min="0" max="100000" step="1" inputmode="numeric" value="${Number(a.completion_bonus_points??500)}"></div><button type="button" onclick="salaJuegosSaveCompletionBonus()">Guardar bono de finalización</button></div><small id="sj-admin-completion-bonus-status" class="mute" role="status" aria-live="polite">Valor configurado: ${Number(a.completion_bonus_points??500)} puntos. Puedes cambiarlo y guardar.</small>
    </div>
    <div class="card">
      <h3 style="margin-top:0">Niveles y desbloqueos</h3>
      <p class="mute">Crea niveles indicando el récord necesario. Los pájaros asignados a ese puntaje solo aparecen para usuarios que ya lo hayan alcanzado.</p>
      <input id="sj-level-id" type="hidden" value=""><div class="row" style="align-items:flex-end"><div style="flex:1;min-width:150px"><label for="sj-level-name">Nombre del nivel</label><input id="sj-level-name" maxlength="40" placeholder="Ej. Maestro del vuelo"></div><div style="width:150px"><label for="sj-level-score">Récord requerido</label><input id="sj-level-score" type="number" min="0" max="500" placeholder="Ej. 25"></div><button type="button" onclick="salaJuegosAdminSaveLevel()">Guardar nivel</button></div>
      ${a.levels.map(l=>`<div class="row" style="padding:8px 0;border-bottom:1px solid var(--line)"><span><b>${esc(l.name)}</b> · ${l.score} puntos · ${l.active?'Activo':'Inactivo'}</span><span class="row" style="gap:6px"><button class="sec" type="button" onclick="salaJuegosAdminEditLevel('${l.id}')">Editar</button><button class="sec" type="button" onclick="salaJuegosAdminToggleLevel('${l.id}',${!l.active})">${l.active?'Desactivar':'Activar'}</button>${Number(l.score)>0?`<button class="sec" type="button" onclick="salaJuegosAdminDeleteLevel('${l.id}')">Eliminar</button>`:''}</span></div>`).join('')}
    </div>
    <div class="card">
      <h3 style="margin-top:0">Catálogo de pájaros</h3>
      <p class="mute">Sube imágenes oficiales para que todos los usuarios puedan escogerlas. Se optimizan automáticamente para el juego.</p>
      <label for="sj-admin-bird-name">Nombre del pájaro</label><input id="sj-admin-bird-name" maxlength="40" placeholder="Ej. Colibrí explorador">
      <label>Imagen del pájaro (PNG, JPG o WebP)</label>
      <input id="sj-admin-bird-file" type="file" accept="image/png,image/jpeg,image/webp" hidden onchange="salaJuegosAdminPreview(this.files[0])">
      <div id="sj-admin-bird-drop" role="button" tabindex="0" onclick="document.getElementById('sj-admin-bird-file').click()" onkeydown="if(event.key==='Enter'||event.key===' '){event.preventDefault();document.getElementById('sj-admin-bird-file').click()}" ondragover="salaJuegosAdminDragOver(event)" ondragleave="salaJuegosAdminDragLeave(event)" ondrop="salaJuegosAdminDrop(event)" style="border:2px dashed var(--teal);border-radius:12px;padding:22px;text-align:center;background:rgba(14,143,131,.06);cursor:pointer;margin:6px 0">
        <div style="font-size:2rem">📥</div><b>Arrastra y suelta aquí la imagen</b><div class="mute">Suelta un archivo de imagen directamente desde tu equipo</div><span class="tag" style="margin-top:8px">O haz clic para elegir un archivo</span>
      </div>
      <p class="mute" id="sj-admin-bird-file-name" style="margin:4px 0"></p>
      <label for="sj-admin-bird-level">Nivel que desbloquea este pájaro</label><select id="sj-admin-bird-level">${a.levels.filter(l=>l.active).map(l=>`<option value="${l.score}">${esc(l.name)} · ${l.score} puntos</option>`).join('')}</select>
      <div id="sj-admin-preview" style="display:none;margin:8px 0;padding:12px;background:var(--bg);border-radius:10px"><img id="sj-admin-preview-img" alt="Vista previa del pájaro" style="width:72px;height:72px;object-fit:contain"><span class="mute" style="margin-left:10px">Vista previa</span></div>
      <button type="button" onclick="salaJuegosAdminSaveBird()">Agregar al catálogo</button>
      <p class="mute" id="sj-admin-bird-status" aria-live="polite">La imagen se guarda en el catálogo común.</p>
    </div>
    <div class="card"><b>Imágenes del catálogo (${a.birds.length})</b>
      ${a.birds.length?a.birds.map(b=>`<div class="row" style="padding:12px 0;border-bottom:1px solid var(--line)">
        <div class="row" style="justify-content:flex-start;gap:12px"><img src="${b.image}" alt="" style="width:54px;height:54px;object-fit:contain;border-radius:10px;background:var(--bg)"><div><b>${esc(b.name)}</b><div class="mute">${b.active?'Disponible':'Oculta'} · Desbloqueo: ${Number(b.unlock_score)||0} pts de récord</div></div></div>
        <div class="row" style="gap:6px"><button type="button" class="sec" onclick="salaJuegosAdminToggleBird('${b.id}',${!b.active})">${b.active?'Ocultar':'Publicar'}</button><button type="button" class="sec" style="color:var(--coral)" onclick="salaJuegosAdminDeleteBird('${b.id}')">Eliminar</button></div>
      </div>`).join(''):'<p class="mute">Todavía no hay imágenes. Agrega la primera arriba.</p>'}
    </div>
    <div class="card"><h3 style="margin-top:0">Récords de usuarios</h3>
      ${a.records.length?a.records.slice(0,20).map((r,i)=>`<div class="rk"><span class="n">${i+1}</span><span>${esc(r.nombre)}</span><span><b>${r.record}</b> · ${r.points} pts</span></div>`).join(''):'<p class="mute">Aún no hay partidas registradas.</p>'}
    </div>
      ${window.salaJuegosKenvueAdminHtml?.() || ''}
`;
  }
  async function loadUser(){
    const c=context(); if(!c||!c.S||!c.S.ced)return;
    const sameUser=String(userStateCed||'')===String(c.S.ced);
    const previousRecord=sameUser?Math.max(0,Number(userState?.record)||0):0;
    userState=await window.rpc('sala_juegos_usuario',{p_ced:c.S.ced,p_clave:c.S.clave});
    userStateCed=String(c.S.ced);
    userState.record=Math.max(0,Number(userState.record??userState.mejor_puntaje)||0,previousRecord);
    loadPipeImages(userState.pipes||{});
    const sel=$('sj-bird-select');
    if(sel){
      sel.innerHTML='<option value="">Pájaro clásico</option>'+(userState.birds||[]).map(b=>`<option value="${b.id}">${esc(b.name)}</option>`).join('');
      if(selectedBird && (userState.birds||[]).some(b=>b.id===selectedBird)) sel.value=selectedBird;
    }
    const safeRecord=Math.max(0,Number(userState.record??userState.mejor_puntaje)||0);
    userState.record=safeRecord;
    setText('sj-best',safeRecord);setText('sj-record-inline','Récord: '+safeRecord);setText('sj-last',userState.last_score);setText('sj-points',userState.points_total);setText('sj-runs',userState.sessions);
    setText('sj-message',`Cada vez que superes tu partida anterior ganas ${userState.points_per_record} puntos. Máximo diario: 100 puntos. Tu mejor puntaje: ${userState.record}.`);const progress=$('sj-level-progress');if(progress){progress.innerHTML='<b>Desbloqueos de pájaros</b><div class="row" style="gap:8px;flex-wrap:wrap;margin-top:7px">'+(userState.levels||[]).map(l=>`<span class="tag">${l.unlocked?'🔓':'🔒'} ${esc(l.name)} · ${l.score} pts</span>`).join('')+'</div>';}
  }
  function setText(id,value){const el=$(id);if(el)el.textContent=String(value??'');}
  function renderCanvas(){
    canvas=$('sj-canvas'); if(!canvas)return;
    ctx=canvas.getContext('2d'); drawIdle();
    if(game&&game.running&&game.paused)showPausedOverlay();
    canvas.onmousedown=e=>{e.preventDefault();if(game&&game.running&&!game.paused)flap();};canvas.style.cursor='pointer';
  }
  document.addEventListener('keydown',e=>{
    const key=String(e.key||'').toLowerCase();
    const target=e.target;
    if(target&&(/^(INPUT|TEXTAREA|SELECT|BUTTON)$/.test(target.tagName)||target.isContentEditable))return;
    if(key==='p'&&!e.repeat&&game&&game.running){
      e.preventDefault();togglePause();return;
    }
    if(key==='s'&&!e.repeat&&game&&game.running&&!game.paused){
      e.preventDefault();flap();
    }
  });
  function loadPipeImages(config){
    pipeTopImage=null;pipeBottomImage=null;
    const load=(src,which)=>{if(!src)return;const img=new Image();img.onload=()=>{if(which==='top')pipeTopImage=img;else pipeBottomImage=img;if(game&&game.running)drawFrame();};img.src=src;};
    load(config.top,'top');load(config.bottom,'bottom');
  }
  function drawIdle(){
    if(!ctx)return;
    const w=canvas.width,h=canvas.height;
    ctx.clearRect(0,0,w,h);ctx.fillStyle='#bdeaf0';ctx.fillRect(0,0,w,h);
    ctx.fillStyle='#e7f8f7';ctx.beginPath();ctx.arc(120,95,42,0,7);ctx.arc(160,90,30,0,7);ctx.arc(510,70,36,0,7);ctx.arc(548,68,25,0,7);ctx.fill();
    ctx.fillStyle='#91cf9a';ctx.beginPath();ctx.moveTo(0,310);ctx.quadraticCurveTo(140,240,280,310);ctx.quadraticCurveTo(480,220,720,300);ctx.lineTo(720,420);ctx.lineTo(0,420);ctx.fill();
    ctx.fillStyle='#d8c17c';ctx.fillRect(0,380,w,40);ctx.fillStyle='#b7a15d';for(let x=0;x<w;x+=28)ctx.fillRect(x,380,14,4);
    drawBird(180,200,0);
  }
  function drawBird(x,y,angle){
    const size=42;
    ctx.save();ctx.translate(x,y);ctx.rotate(angle||0);
    if(birdImage&&birdImage.complete&&birdImage.naturalWidth){ctx.drawImage(birdImage,-size/2,-size/2,size,size);}
    else{ctx.fillStyle='#f7c84b';ctx.beginPath();ctx.ellipse(0,0,19,15,0,0,Math.PI*2);ctx.fill();ctx.fillStyle='#f29b37';ctx.beginPath();ctx.moveTo(15,-1);ctx.lineTo(30,5);ctx.lineTo(15,9);ctx.fill();ctx.fillStyle='#18384a';ctx.beginPath();ctx.arc(7,-6,2.8,0,7);ctx.fill();ctx.fillStyle='#fff';ctx.beginPath();ctx.arc(8,-7,1,0,7);ctx.fill();}
    ctx.restore();
  }
  let birdImage=null;
  function chooseBird(){
    birdImage=null;
    const b=(userState?.birds||[]).find(x=>x.id===selectedBird);
    if(b&&b.image){const im=new Image();im.onload=()=>{birdImage=im;drawIdle();};im.src=b.image;}
    else drawIdle();
  }
  function sound(type){if(!soundEnabled)return;try{const AC=window.AudioContext||window.webkitAudioContext;if(!AC)return;if(!audioCtx)audioCtx=new AC();if(audioCtx.state==='suspended')audioCtx.resume();const now=audioCtx.currentTime;const cfg={flap:[520,.07,'sine',.045],pass:[760,.11,'triangle',.06],score:[980,.14,'sine',.07],hit:[150,.24,'sawtooth',.08],start:[640,.09,'sine',.04]};const v=cfg[type]||cfg.flap;const o=audioCtx.createOscillator(),g=audioCtx.createGain();o.type=v[2];o.frequency.setValueAtTime(v[0],now);if(type==='hit')o.frequency.exponentialRampToValueAtTime(65,now+v[1]);if(type==='score')o.frequency.exponentialRampToValueAtTime(1350,now+v[1]);g.gain.setValueAtTime(v[3],now);g.gain.exponentialRampToValueAtTime(.001,now+v[1]);o.connect(g);g.connect(audioCtx.destination);o.start(now);o.stop(now+v[1]);}catch(e){}}function toggleSound(){soundEnabled=!soundEnabled;const b=$('sj-sound-toggle');if(b)b.textContent=soundEnabled?'🔊 Sonidos activados':'🔇 Sonidos desactivados';if(soundEnabled)sound('start');}function flap(){if(!game||!game.running||game.paused)return;game.vy=-7.1;sound('flap');}
  function showPausedOverlay(){
    cancelAnimationFrame(raf);
    drawFrame();
    const overlay=$('sj-overlay'),button=$('sj-pause');
    if(overlay){overlay.style.display='flex';overlay.innerHTML='<div style="background:rgba(255,255,255,.96);color:#17364b;padding:20px 26px;border-radius:16px;max-width:330px;box-shadow:0 8px 24px rgba(0,0,0,.18)"><div style="font-size:2rem">⏸️</div><b>Partida pausada</b><div style="font-size:.92rem;margin-top:5px">Tu recorrido está guardado en pantalla. Pulsa <b>P</b> para continuar cuando estés listo.</div><div style="font-size:1.05rem;margin-top:8px">Puntaje actual: <b>'+game.score+'</b></div></div>';}
    if(button){button.textContent='▶ Continuar (P)';button.disabled=false;}
    setText('sj-message','Partida pausada. Pulsa P o Continuar para retomar exactamente donde quedaste.');
  }
  function togglePause(){
    if(!game||!game.running||game.finishing)return;
    game.paused=!game.paused;
    const overlay=$('sj-overlay'),button=$('sj-pause');
    if(game.paused)showPausedOverlay();
    else{
      game.lastTime=0;
      if(overlay)overlay.style.display='none';
      if(button){button.textContent='⏸ Pausar (P)';button.disabled=false;}
      setText('sj-message','¡Seguimos! Tu recorrido continúa desde el mismo punto.');
      cancelAnimationFrame(raf);loop();
    }
  }
  function pauseToggle(){togglePause();}
  async function start(){
    if(game&&game.running)return;
    const c=context();if(!c?.S)return;
    const button=$('sj-start');if(button){button.disabled=true;button.textContent='Preparando…';}
    try{
      sessionId=await window.rpc('sala_juegos_iniciar_partida',{p_ced:c.S.ced,p_clave:c.S.clave});
      game={running:true,paused:false,finishing:false,score:0,vy:0,y:190,frame:0,spawnClock:0,pipes:[],lastTime:0};sound('start');
      const pauseButton=$('sj-pause');if(pauseButton){pauseButton.disabled=false;pauseButton.textContent='⏸ Pausar (P)';}
      const ov=$('sj-overlay');if(ov)ov.style.display='none';
      setText('sj-message','¡A volar! Haz clic con el botón izquierdo del mouse sobre el juego para impulsarte.');
      if(button){button.disabled=false;button.textContent='Partida en curso';button.blur();}
      cancelAnimationFrame(raf);loop();
    }catch(e){if(button){button.disabled=false;button.textContent='▶ Jugar';}alert(e.message||'No se pudo iniciar la partida.');}
  }
  function loop(timestamp=0){
    if(!game||!game.running||game.finishing||game.paused)return;
    const w=canvas.width,h=canvas.height;
    const elapsed=game.lastTime?Math.min((timestamp-game.lastTime)/16.667,2):1;
    game.lastTime=timestamp;game.frame+=elapsed;
    const difficulty=Math.min(game.score,60);
    const speed=(2.75+Math.min(difficulty*.035,2.1))*(Number(window.__sjKenvueSelectedLevelData?.speed)||1);
    const gap=Math.max(100,(Number(window.__sjKenvueSelectedLevelData?.gap)||154)-Math.min(difficulty*.85,48));
    game.vy+=.38*elapsed;game.y+=game.vy*elapsed;
    game.spawnClock+=elapsed;
    const spawnEvery=Math.max(72,Math.round(105*2.75/speed));
    if(game.spawnClock>=spawnEvery){
      game.spawnClock-=spawnEvery;
      const top=65+Math.random()*Math.max(35,150-(difficulty*.35));
      game.pipes.push({x:w+10,top,bottom:top+gap,passed:false});
    }
    game.pipes.forEach(p=>{p.x-=speed*elapsed;if(!p.passed&&p.x+73<180){p.passed=true;game.score++;sound('score');}});
    game.pipes=game.pipes.filter(p=>p.x>-75);
    drawFrame();
    // Hitboxes extra reducidas: el dibujo del pájaro y los tubos no representa toda el área de colisión.
    const birdHalf=4,birdLeft=180-birdHalf,birdRight=180+birdHalf,birdTop=game.y-birdHalf,birdBottom=game.y+birdHalf;
    let hit=birdTop<0||birdBottom>380;
    const overlaps=(left,right,top,bottom)=>birdRight>left&&birdLeft<right&&birdBottom>top&&birdTop<bottom;
    for(const p of game.pipes){
      const capHeight=18,pipeLeft=p.x+24,pipeRight=p.x+42,bodyLeft=p.x+27,bodyRight=p.x+39;
      const topBody=overlaps(bodyLeft,bodyRight,4,Math.max(4,p.top-capHeight+4));
      const topRim=overlaps(pipeLeft,pipeRight,Math.max(4,p.top-capHeight+4),p.top-7);
      const bottomRim=overlaps(pipeLeft,pipeRight,p.bottom+7,p.bottom+capHeight-4);
      const bottomBody=overlaps(bodyLeft,bodyRight,p.bottom+capHeight-4,376);
      if(topBody||topRim||bottomRim||bottomBody)hit=true;
    }
    if(hit){endGame();return;}
    raf=requestAnimationFrame(loop);
  }
  // Renderiza los tubos en 9 segmentos verticales: conserva la boca sin deformarla
  // y adapta solamente el cuerpo a la altura disponible.
  function drawPipeImage(img,x,y,width,height,side){
    if(!img||!img.complete||!img.naturalWidth||!img.naturalHeight||height<=0)return false;
    const sw=img.naturalWidth,sh=img.naturalHeight;
    const scaleX=width/sw;
    const capSource=Math.max(1,Math.round(sh*.085));
    const capDest=capSource*scaleX;
    if(height<=capDest){
      const cropH=Math.max(1,Math.min(sh,height/scaleX));
      const sy=side==='top'?sh-cropH:0;
      ctx.drawImage(img,0,sy,sw,cropH,x,y,width,height);
      return true;
    }
    const bodySource=sh-capSource;
    const bodyDest=height-capDest;
    if(side==='top'){
      ctx.drawImage(img,0,0,sw,bodySource,x,y,width,bodyDest);
      ctx.drawImage(img,0,bodySource,sw,capSource,x,y+bodyDest,width,capDest);
    }else{
      ctx.drawImage(img,0,0,sw,capSource,x,y,width,capDest);
      ctx.drawImage(img,0,capSource,sw,bodySource,x,y+capDest,width,bodyDest);
    }
    return true;
  }
  function drawFrame(){
    const w=canvas.width,h=canvas.height;ctx.clearRect(0,0,w,h);
    if(window.__sjKenvueBackground&&window.__sjKenvueBackground.complete&&window.__sjKenvueBackground.naturalWidth){ctx.drawImage(window.__sjKenvueBackground,0,0,w,h);}else{ctx.fillStyle='#bdeaf0';ctx.fillRect(0,0,w,h);}
    ctx.fillStyle='#e9f8f6';for(let i=0;i<4;i++){const x=((i*205-game.frame*.35)%(w+100)+w+100)%(w+100);ctx.beginPath();ctx.arc(x,85+(i%2)*45,24,0,7);ctx.arc(x+25,82+(i%2)*45,30,0,7);ctx.arc(x+55,88+(i%2)*45,22,0,7);ctx.fill();}
    ctx.fillStyle='#98d19a';ctx.beginPath();ctx.moveTo(0,320);ctx.quadraticCurveTo(150,245,300,320);ctx.quadraticCurveTo(510,250,720,310);ctx.lineTo(720,420);ctx.lineTo(0,420);ctx.fill();
    const levelPipeTop=window.__sjKenvuePipeImages?.top||null,levelPipeBottom=window.__sjKenvuePipeImages?.bottom||null;
    game.pipes.forEach(p=>{
      const pipeX=p.x-7,pipeWidth=80;
      if(!drawPipeImage(levelPipeTop,pipeX,0,pipeWidth,p.top,'top')){
        ctx.fillStyle='#269b59';ctx.fillRect(p.x,0,66,Math.max(0,p.top-18));ctx.fillRect(pipeX,p.top-18,pipeWidth,18);ctx.fillStyle='rgba(255,255,255,.18)';ctx.fillRect(p.x+9,0,8,Math.max(0,p.top-18));
      }
      if(!drawPipeImage(levelPipeBottom,pipeX,p.bottom,pipeWidth,Math.max(0,420-p.bottom),'bottom')){
        ctx.fillStyle='#269b59';ctx.fillRect(pipeX,p.bottom,pipeWidth,18);ctx.fillRect(p.x,p.bottom+18,66,Math.max(0,420-p.bottom-18));ctx.fillStyle='rgba(255,255,255,.18)';ctx.fillRect(p.x+9,p.bottom+18,8,Math.max(0,420-p.bottom-18));
      }
    });
    ctx.fillStyle='#d8c17c';ctx.fillRect(0,380,w,40);ctx.fillStyle='#b7a15d';for(let x=0;x<w;x+=28)ctx.fillRect(x,380,14,4);
    drawBird(180,game.y,Math.min(.55,Math.max(-.45,game.vy*.06)));
    ctx.fillStyle='#17384a';ctx.font='800 48px system-ui';ctx.textAlign='center';ctx.fillText(String(game.score),w/2,65);
  }
  async function endGame(){
    game.running=false;game.paused=false;game.finishing=true;cancelAnimationFrame(raf);sound('hit');
    const pauseButton=$('sj-pause');if(pauseButton){pauseButton.disabled=true;pauseButton.textContent='⏸ Pausar (P)';}
    const score=game.score;const button=$('sj-start');if(button){button.disabled=true;button.textContent='Guardando…';}
    const ov=$('sj-overlay');if(ov){ov.style.display='flex';ov.innerHTML='<div style="background:rgba(255,255,255,.96);color:#17364b;padding:18px 24px;border-radius:16px;max-width:330px"><div style="font-size:2rem">💥</div><b>¡Fin de la partida!</b><div style="font-size:1.1rem;margin:6px 0">Puntaje: '+score+'</div><div class="mute">Guardando tu resultado…</div></div>';}
    try{
      const c=context();
      const result=await window.rpc('sala_juegos_finalizar_partida',{p_ced:c.S.ced,p_clave:c.S.clave,p_sesion:sessionId,p_puntaje:score});
      const previousRecord=Math.max(0,Number(userState?.record)||0);
      const returnedRecord=Math.max(0,Number(result?.record??result?.mejor_puntaje)||0);
      const savedRecord=Math.max(previousRecord,returnedRecord,score);
      userState={...(userState||{}),record:savedRecord,last_score:score,points_total:Number(result?.points_total??userState?.points_total)||0,sessions:Number(result?.sessions??userState?.sessions)||0,points_per_record:result?.points_per_record??userState?.points_per_record};
      const appContext=context();
      if(result.points_earned>0&&appContext?.D?.ranking){const own=appContext.D.ranking.find(x=>String(x.cedula)===String(c.S.ced));if(own){own.puntos=(Number(own.puntos)||0)+Number(result.points_earned);appContext.D.ranking.sort((a,b)=>(Number(b.puntos)||0)-(Number(a.puntos)||0)||String(a.nombre).localeCompare(String(b.nombre)));}}
      setText('sj-best',savedRecord);setText('sj-record-inline','Récord: '+savedRecord);setText('sj-last',score);setText('sj-points',userState.points_total);setText('sj-runs',userState.sessions);
      let message=result.completion_bonus>0?'¡Completaste todos los niveles y recibiste +'+Number(result.completion_bonus).toLocaleString('es-CO')+' puntos de bonificación!':result.replay?(result.new_record?'¡Nuevo récord personal: '+result.record+' puntos! Se actualizaron tus desbloqueos de pájaros. Esta repetición no entrega puntos adicionales.':'Repetición de nivel: puedes practicar y mejorar tu récord. Esta partida no suma puntos de recompensa ni vuelve a otorgar el bono de mundos.') :result.first_session?'¡Puntaje de referencia guardado! En tu próxima partida intenta superar este resultado para ganar puntos.':result.beat_previous?(result.points_earned>0?'¡Superaste tu partida anterior! Ganaste +'+result.points_earned+' puntos.':'Superaste tu partida anterior, pero la recompensa está configurada en 0 puntos.'):'Esta vez no superaste tu partida anterior ('+result.previous_score+'). ¡Inténtalo de nuevo!';
      if(Number(result.daily_points_remaining)===0) message+=' Ya alcanzaste el máximo diario de 100 puntos de recompensa; puedes seguir jugando y mejorando tu récord.';
      if(result.level_completed) message+=' ¡Nivel completado! Has alcanzado el récord objetivo.';
      setText('sj-message',message);
      if(ov)ov.innerHTML='<div style="background:rgba(255,255,255,.96);color:#17364b;padding:18px 24px;border-radius:16px;max-width:340px"><div style="font-size:2rem">'+(result.new_record?'🏆':'🐤')+'</div><b>'+(result.new_record?'¡Nuevo récord personal!':result.beat_previous?'¡Superaste tu partida anterior!':'¡Buen intento!')+'</b><div style="font-size:1.15rem;margin:6px 0">Puntaje: '+score+'</div><div>'+esc(message)+'</div></div>';
      await loadUser();game.finishing=false;if(button){button.disabled=false;button.textContent='↻ Volver a jugar';}
    }catch(e){
      setText('sj-message','No pudimos guardar la partida: '+(e.message||'error de conexión')+'. Actualiza la sección para verificar el resultado.');
      if(ov)ov.innerHTML='<div style="background:#fff;color:#8d2f20;padding:18px 24px;border-radius:16px"><b>No se pudo guardar el resultado</b><div>'+esc(e.message||'Error de conexión')+'</div></div>';
      if(button){button.disabled=false;button.textContent='Volver a intentar';}
      if(game)game.finishing=false;
    }
  }
  function selectBird(id){const allowed=(userState?.birds||[]).some(b=>b.id===id);selectedBird=allowed?(id||null):null;chooseBird();setText('sj-bird-status',allowed?'Pájaro seleccionado.':'Usando el pájaro clásico.');}
  async function adminLoad(){
    const c=context();if(!c?.S?.a)return;
    const panel=$('sj-admin-flappy');if(!panel)return;
    panel.innerHTML='<div class="card"><p class="mute">Cargando configuración de Flappy Bird…</p></div>';
    try{
      adminState=await window.rpc('sala_juegos_admin_estado',{p_admin:c.S.clave});
      panel.innerHTML=adminContent();
    }catch(e){
      panel.innerHTML='<div class="card err">No se pudo cargar Flappy Bird: '+esc(e.message)+'</div>';
      throw e;
    }
  }
  async function adminPipePreview(which,file){
    if(!file)return;
    try{
      const data=await compressImage(file);
      if(data.length>480000)throw new Error('La imagen optimizada sigue siendo muy pesada. Usa una imagen más sencilla o con menos detalle.');
      if(!window._sjPipeImages)window._sjPipeImages={};
      window._sjPipeImages[which]=data;
      const box=$(which==='top'?'sj-pipe-top-preview':'sj-pipe-bottom-preview');
      if(box)box.innerHTML='<img alt="Vista previa de tubería" src="'+data+'" style="max-height:100px;max-width:100%;object-fit:contain">';
      const status=$('sj-pipes-status');if(status)status.textContent='Imagen preparada.';
    }catch(e){alert(e.message);}
  }
  async function savePipes(){
    const c=context(),current=adminState?.pipes||{};
    const top=window._sjPipeImages?.top||current.top||null;
    const bottom=window._sjPipeImages?.bottom||current.bottom||null;
    if(!top||!bottom){alert('Carga las imágenes del tubo superior y del tubo inferior antes de guardar.');return;}
    const status=$('sj-pipes-status');if(status)status.textContent='Guardando diseño…';
    try{
      await window.rpc('sala_juegos_admin_guardar_tubos',{p_admin:c.S.clave,p_imagen_superior:top,p_imagen_inferior:bottom});
      window._sjPipeImages={};
      await adminLoad();
      const msg=$('sj-pipes-status');if(msg)msg.textContent='Diseño guardado y publicado para todos los usuarios.';
      alert('Diseño de tuberías guardado.');
    }catch(e){if(status)status.textContent='No se pudo guardar el diseño.';alert(e.message||'No se pudo guardar el diseño.');}
  }
  async function savePoints(){
    const c=context(),n=Number($('sj-admin-points')?.value);
    if(!Number.isInteger(n)||n<0||n>1000){alert('Los puntos deben estar entre 0 y 1000.');return;}
    try{await window.rpc('sala_juegos_admin_set_puntos',{p_admin:c.S.clave,p_puntos:n});await adminLoad();alert('Puntos por superar la partida anterior actualizados.');}
    catch(e){alert(e.message);}
  }
  async function savePoints(){
    const c=context(),n=Number($('sj-admin-points')?.value);
    if(!Number.isInteger(n)||n<0||n>1000){alert('Los puntos deben estar entre 0 y 1000.');return;}
    try{await window.rpc('sala_juegos_admin_set_puntos',{p_admin:c.S.clave,p_puntos:n});await adminLoad();alert('Puntos por superar la partida anterior actualizados.');}
    catch(e){alert(e.message);}
  }
  async function saveCompletionBonus(){
    const c=context(),input=$('sj-admin-completion-bonus');
    if(!c?.S?.a||!c.S.clave){alert('No se pudo validar la sesión de administrador.');return;}
    if(!input){alert('No se encontró el campo del bono. Recarga la sección de administración e inténtalo de nuevo.');return;}
    const n=Number(input.value);
    if(!Number.isInteger(n)||n<0||n>100000){alert('El bono debe ser un número entero entre 0 y 100000.');input.focus();return;}
    const button=input.closest('.row')?.querySelector('button');
    const status=$('sj-admin-completion-bonus-status');
    if(button){button.disabled=true;button.textContent='Guardando…';}
    if(status)status.textContent='Guardando configuración…';
    try{
      await window.rpc('sala_juegos_admin_set_bono_finalizacion',{p_admin:c.S.clave,p_puntos:n});
      adminState={...(adminState||{}),completion_bonus_points:n};
      input.value=String(n);
      if(status)status.textContent='Guardado correctamente. Cada usuario que complete todos los niveles activos recibirá '+n+' puntos (una sola vez).';
      if(button)button.textContent='Guardado';
    }catch(e){
      const message=e?.message||'No fue posible guardar el bono.';
      if(status)status.textContent='Error al guardar: '+message;
      alert(message);
      if(button)button.textContent='Reintentar guardado';
    }finally{
      if(button)button.disabled=false;
    }
  }
  function compressImage(file){
    return new Promise((resolve,reject)=>{
      if(!file) return reject(new Error('Selecciona una imagen.'));
      if(!/^image\/(png|jpeg|webp)$/.test(file.type)) return reject(new Error('Formato no válido. Usa PNG, JPG o WebP.'));
      if(file.size>12*1024*1024) return reject(new Error('La imagen supera 12 MB. Elige una imagen más ligera.'));
      const reader=new FileReader();
      reader.onerror=()=>reject(new Error('No se pudo leer el archivo.'));
      reader.onload=()=>{
        const image=new Image();
        image.onerror=()=>reject(new Error('El archivo no contiene una imagen válida.'));
        image.onload=()=>{
          const max=640,scale=Math.min(1,max/Math.max(image.naturalWidth,image.naturalHeight));
          const width=Math.max(1,Math.round(image.naturalWidth*scale)),height=Math.max(1,Math.round(image.naturalHeight*scale));
          const canvas=document.createElement('canvas');canvas.width=width;canvas.height=height;
          const context=canvas.getContext('2d');
          if(!context) return reject(new Error('No fue posible preparar la imagen.'));
          context.clearRect(0,0,width,height);context.drawImage(image,0,0,width,height);
          try{resolve(canvas.toDataURL('image/webp',.82));}catch(e){reject(new Error('No se pudo optimizar la imagen.'));}
        };
        image.src=reader.result;
      };
      reader.readAsDataURL(file);
    });
  }
  async function adminPreview(file){
    if(!file)return;
    const status=$('sj-admin-bird-file-name');
    try{
      if(status)status.textContent='Procesando '+file.name+'…';
      const data=await compressImage(file);
      const img=$('sj-admin-preview-img');if(img)img.src=data;
      const box=$('sj-admin-preview');if(box)box.style.display='flex';
      window._sjAdminImage=data;
      if(status)status.textContent='Imagen lista: '+file.name+' · '+Math.round(file.size/1024)+' KB';
      const input=$('sj-admin-bird-file');if(input)input.value='';
    }catch(e){
      window._sjAdminImage=null;
      if(status)status.textContent=e.message;
      alert(e.message);
    }
  }
  function adminDragOver(event){event.preventDefault();event.stopPropagation();const zone=$('sj-admin-bird-drop');if(zone)zone.style.background='rgba(14,143,131,.18)';}
  function adminDragLeave(event){event.preventDefault();const zone=$('sj-admin-bird-drop');if(zone)zone.style.background='rgba(14,143,131,.06)';}
  function adminDrop(event){event.preventDefault();event.stopPropagation();adminDragLeave(event);const files=event.dataTransfer?.files;if(files&&files.length)adminPreview(files[0]);}
  async function saveBird(){
    const c=context(),name=$('sj-admin-bird-name')?.value.trim(),img=window._sjAdminImage;
    if(!name||name.length<2){alert('Escribe un nombre para el pájaro.');return;}
    if(!img){alert('Selecciona primero una imagen.');return;}
    try{await window.rpc('sala_juegos_admin_ave_guardar',{p_admin:c.S.clave,p_id:null,p_nombre:name,p_imagen:img,p_activa:true,p_unlock_score:Number($('sj-admin-bird-level')?.value)||0});window._sjAdminImage=null;await adminLoad();alert('Imagen agregada al catálogo para todos los usuarios.');}
    catch(e){alert(e.message);}
  }
  async function saveLevel(){const c=context(),id=$('sj-level-id')?.value||null,name=$('sj-level-name')?.value.trim(),score=Number($('sj-level-score')?.value);if(!name||name.length<2||!Number.isInteger(score)||score<0||score>500){alert('Indica un nombre y un puntaje requerido entre 0 y 500.');return;}try{await window.rpc('sala_juegos_admin_nivel_guardar',{p_admin:c.S.clave,p_id:id,p_nombre:name,p_puntaje:score,p_activa:true});await adminLoad();}catch(e){alert(e.message);}}
  function editLevel(id){const l=(adminState?.levels||[]).find(x=>x.id===id);if(!l)return;$('sj-level-id').value=l.id;$('sj-level-name').value=l.name;$('sj-level-score').value=l.score;$('sj-level-name').focus();}
  async function toggleLevel(id,active){const c=context(),l=(adminState?.levels||[]).find(x=>x.id===id);if(!l)return;try{await window.rpc('sala_juegos_admin_nivel_guardar',{p_admin:c.S.clave,p_id:id,p_nombre:l.name,p_puntaje:l.score,p_activa:active});await adminLoad();}catch(e){alert(e.message);}}
  async function deleteLevel(id){if(!confirm('¿Eliminar este nivel?'))return;const c=context();try{await window.rpc('sala_juegos_admin_nivel_eliminar',{p_admin:c.S.clave,p_id:id});await adminLoad();}catch(e){alert(e.message);}}
  async function toggleBird(id,active){
    const c=context(),b=(adminState?.birds||[]).find(x=>x.id===id);if(!b)return;
    try{await window.rpc('sala_juegos_admin_ave_guardar',{p_admin:c.S.clave,p_id:id,p_nombre:b.name,p_imagen:b.image,p_activa:active,p_unlock_score:Number(b.unlock_score)||0});await adminLoad();}
    catch(e){alert(e.message);}
  }
  async function deleteBird(id){
    if(!confirm('¿Eliminar esta imagen del catálogo?'))return;
    const c=context();try{await window.rpc('sala_juegos_admin_ave_eliminar',{p_admin:c.S.clave,p_id:id});await adminLoad();}
    catch(e){alert(e.message);}
  }
  window.salaJuegosSelectGame=function(){
    const flappy=document.getElementById('sj-game-flappy');
    if(flappy)flappy.hidden=false;
    document.querySelectorAll('[data-kg-game]').forEach(b=>b.classList.toggle('on',b.getAttribute('data-kg-game')==='flappy'));
    window.salaJuegosInit?.();
  };
  window.salaJuegosHtml=userHtml;
  let adminSelectedTab=null;
  async function selectAdminTab(tab){
    if(tab!==null&&!['flappy','typing','puzzle','million','stop','papa','guitar'].includes(tab))return;
    adminSelectedTab=tab;
    ['flappy','typing','puzzle','million','stop','papa','guitar'].forEach(id=>{
      const panel=$('sj-admin-'+id);if(panel)panel.style.display=id===tab?'block':'none';
      const button=document.querySelector('[data-sj-admin-tab="'+id+'"]');
      if(button){button.classList.toggle('sec',id!==tab);button.setAttribute('aria-pressed',id===tab?'true':'false');}
    });
    if(!tab)return;
    try{
      if(tab==='flappy')await adminLoad();
      else if(tab==='typing')await window.mecanografiaAdminInit?.();
      else if(tab==='puzzle')await window.rompecabezasAdminInit?.();
      else if(tab==='million'){
        const panel=$('sj-admin-million');
        if(panel&&!panel.dataset.loaded){
          if(typeof window.kingoMillionAdminHtml!=='function'||typeof window.kingoMillionAdminInit!=='function')throw new Error('El módulo de La pregunta del millón no terminó de cargarse. Recarga la página e inténtalo de nuevo.');
          panel.innerHTML=window.kingoMillionAdminHtml();
          panel.dataset.loaded='1';
        }
        if(typeof window.kingoMillionAdminInit!=='function')throw new Error('No está disponible la inicialización administrativa de La pregunta del millón.');
        await window.kingoMillionAdminInit();
      }else if(tab==='stop'){
        const panel=$('sj-admin-stop');
        if(panel&&!panel.dataset.loaded){panel.innerHTML=window.kingoStopAdminHtml?.()||'<div class="card">No se pudo abrir la configuración.</div>';panel.dataset.loaded='1';}
        await window.kingoStopAdminInit?.();
      }else if(tab==='guitar'){
        const panel=$('sj-admin-guitar');
        if(panel&&!panel.dataset.loaded){panel.innerHTML=window.guitarKingoAdminHtml?.()||'<div class="card">No se pudo abrir Guitar KINGO.</div>';panel.dataset.loaded='1';}
        if(typeof window.guitarKingoAdminInit!=='function')throw new Error('El módulo Guitar KINGO no terminó de cargar.');
        await window.guitarKingoAdminInit();
      }else if(tab==='papa'){
        const panel=$('sj-admin-papa');
        if(panel&&!panel.dataset.loaded){panel.innerHTML=window.papaCalienteAdminHtml?.()||'<div class="card">No se pudo abrir Papa Caliente.</div>';panel.dataset.loaded='1';}
        if(typeof window.papaCalienteAdminInit!=='function')throw new Error('El módulo Papa Caliente no terminó de cargar.');
        await window.papaCalienteAdminInit();
      }
    }catch(e){const panel=$('sj-admin-'+tab);if(panel)panel.innerHTML='<div class="card err">No se pudo abrir esta configuración: '+esc(e.message)+'</div>';}
    if(tab){const panel=$('sj-admin-'+tab);if(panel&&!panel.querySelector('[data-sj-admin-back]'))panel.insertAdjacentHTML('afterbegin','<div style="display:flex;justify-content:flex-end;margin:0 0 10px"><button type="button" class="sec" data-sj-admin-back onclick="salaJuegosAdminSelect(null)">← Volver al menú de juegos</button></div>');}
  }
  window.salaJuegosAdminSelect=selectAdminTab;
  window.salaJuegosAdminHtml=adminHtml;
  window.salaJuegosInit=async function(){
    // Cada juego se inicia de forma independiente: una consulta lenta nunca bloquea a los demás.
    renderCanvas();
    const jobs=[];
    const launch=(label,fn,onError)=>{
      const task=Promise.resolve().then(fn).catch(error=>{
        console.error('[KinGo] Error iniciando '+label+':',error);
        try{onError?.(error);}catch(e){}
      });
      jobs.push(task);
    };
    // STOP y La pregunta del millón se inicializan únicamente desde su panel
    // seleccionado en mecanografia.js; evita cargar nodos ocultos o duplicados.
    launch('Flappy Bird',async()=>{await loadUser();chooseBird();},error=>setText('sj-message','No se pudo cargar Flappy Bird: '+(error.message||'Error')));
    return Promise.allSettled(jobs);
  };
  window.salaJuegosAdminInit=async function(){const active=adminSelectedTab;adminSelectedTab=null;await selectAdminTab(active);};
  window.salaJuegosAdminIsActive=()=>!!adminSelectedTab;
  window.salaJuegosStart=start;
  window.salaJuegosSelectBird=selectBird;
  window.salaJuegosPauseToggle=pauseToggle;
  window.salaJuegosPauseIfRunning=function(){if(game&&game.running&&!game.paused&&!game.finishing)togglePause();};
  
  
  window.salaJuegosAdminPreview=adminPreview;window.salaJuegosAdminDragOver=adminDragOver;window.salaJuegosAdminDragLeave=adminDragLeave;window.salaJuegosAdminDrop=adminDrop;window.salaJuegosToggleSound=toggleSound;window.salaJuegosAdminSaveLevel=saveLevel;window.salaJuegosAdminEditLevel=editLevel;window.salaJuegosAdminToggleLevel=toggleLevel;window.salaJuegosAdminDeleteLevel=deleteLevel;
  window.salaJuegosAdminSaveBird=saveBird;
  window.salaJuegosAdminPipePreview=adminPipePreview;window.salaJuegosAdminSavePipes=savePipes;
  window.salaJuegosSavePoints=savePoints;
  window.salaJuegosSaveCompletionBonus=saveCompletionBonus;
  window.salaJuegosAdminToggleBird=toggleBird;
  window.salaJuegosAdminDeleteBird=deleteBird;
})();
