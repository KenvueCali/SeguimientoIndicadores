/* KinGo ¿Adivina quién soy? · opción A
   Cada participante tiene una imagen secreta que solo ven sus compañeros.
   La lectura de imágenes, pistas y respuestas se filtra y valida en RPC de Supabase. */
(function(){
  'use strict';
  const $=(id,root=document)=>root.getElementById(id);
  const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const ctx=()=>window.getSalaJuegosContext?.();
  const rpc=(name,args)=>window.rpc(name,args);
  const KEY='kingo-adivina-room';
  let root=null,roomId=null,state=null,poll=null,clock=null,lastSig='',busy=false,active=false,adminImage=null;

  function credentials(){
    const c=ctx();
    if(!c?.S?.ced||!c?.S?.clave)throw new Error('No pudimos validar tu sesión. Vuelve a ingresar a KinGo.');
    return {p_ced:c.S.ced,p_clave:c.S.clave};
  }
  function el(){root=$('kingo-adivina-root');return root;}
  function remember(id){roomId=id||null;try{if(id)localStorage.setItem(KEY,id);else localStorage.removeItem(KEY);}catch(e){}}
  function sig(s){
    if(!s)return '';
    return JSON.stringify({room:s.room,players:s.players,visible_images:s.visible_images,my_result:s.my_result,my_requested_hints:s.my_requested_hints,summary:s.summary});
  }
  function shell(content){
    return '<div class="kaw-shell"><div class="kaw-hero"><div><small>SALA DE JUEGOS · KIN-GO</small><h2>🕵️ ¿Adivina quién soy?</h2><p>Cada persona tiene una imagen secreta. Tus compañeros la ven y preparan pistas para ayudarte a descubrirla.</p></div><span aria-hidden="true">❔</span></div>'+content+'</div>';
  }
  function style(){
    if($('kaw-style'))return;
    const st=document.createElement('style');st.id='kaw-style';
    st.textContent=`
      #kingo-adivina-root{min-width:0}.kaw-shell{display:grid;gap:12px}
      .kaw-hero{display:flex;align-items:center;justify-content:space-between;gap:14px;padding:20px;border-radius:17px;color:#fff;background:linear-gradient(125deg,#172f59,#57468f 62%,#16858b)}
      .kaw-hero small{letter-spacing:.13em;opacity:.8;font-weight:800}.kaw-hero h2{color:#fff;margin:5px 0;font-size:1.5rem}.kaw-hero p{margin:0;color:#e8edff}.kaw-hero>span{font-size:3rem}
      .kaw-card{background:var(--card,#fff);border:1px solid var(--line);border-radius:14px;padding:15px;min-width:0}
      .kaw-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px}
      .kaw-card input,.kaw-card textarea{width:100%;box-sizing:border-box}.kaw-card textarea{min-height:68px;resize:vertical}
      .kaw-muted{color:var(--mute,#66768a);font-size:.88rem}.kaw-row{display:flex;align-items:center;justify-content:space-between;gap:9px;flex-wrap:wrap}
      .kaw-code{font-size:2rem;font-weight:950;letter-spacing:.16em;color:#4355a1}.kaw-players{display:flex;gap:7px;flex-wrap:wrap;margin-top:9px}
      .kaw-chip{padding:6px 10px;border-radius:99px;background:var(--bg,#f3f5fa);border:1px solid var(--line);font-size:.84rem}
      .kaw-image{width:100%;aspect-ratio:16/10;object-fit:contain;background:#f5f6fa;border-radius:10px;border:1px solid #e1e5ed}
      .kaw-hint{padding:10px 12px;margin:7px 0;border-radius:10px;background:#f1f5ff;border:1px solid #dce5ff;color:#26385c}
      .kaw-hidden{padding:24px;border:1px dashed #aab5cb;border-radius:12px;text-align:center;background:var(--bg,#f5f7fb)}
      .kaw-status{padding:11px 13px;border-radius:10px;background:#eef7f3;color:#17674b}.kaw-error{padding:11px 13px;border-radius:10px;background:#fff0ed;color:#9e3029}
      .kaw-progress{height:8px;background:#e8edf5;border-radius:99px;overflow:hidden}.kaw-progress i{display:block;height:100%;background:linear-gradient(90deg,#5266c8,#1c9b89)}
      .kaw-actions{display:flex;gap:8px;flex-wrap:wrap;align-items:center}.kaw-actions button{margin:0}
      .kaw-timer{font-weight:900;font-size:1.15rem;padding:7px 12px;border-radius:99px;background:#eef2ff;color:#394e9b;font-variant-numeric:tabular-nums}
      .kaw-admin-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:10px}
      .kaw-admin-grid label{display:block;font-weight:700;font-size:.84rem}.kaw-admin-grid input{margin:4px 0 9px}
      @media(max-width:600px){.kaw-hero{padding:15px}.kaw-hero h2{font-size:1.25rem}.kaw-card{padding:12px}}
    `;
    document.head.appendChild(st);
  }
  function lobby(message=''){
    const r=el();if(!r)return;lastSig='';
    r.innerHTML=shell(`
      <div class="kaw-grid">
        <section class="kaw-card"><h3>Crear partida</h3><p class="kaw-muted">Crea una sala privada y comparte el código con tus compañeros.</p><button type="button" onclick="kingoAdivinaCrear()" style="width:100%">＋ Crear sala</button><p class="kaw-muted">De 2 a 4 jugadores por grupo.</p></section>
        <section class="kaw-card"><h3>Unirme a una partida</h3><p class="kaw-muted">Ingresa el código que te compartieron.</p><label for="kaw-code">Código de sala</label><input id="kaw-code" maxlength="6" placeholder="Ej. A4K8Q2" autocomplete="off" style="text-transform:uppercase;letter-spacing:.14em;font-weight:900"><button type="button" class="sec" onclick="kingoAdivinaUnirse()" style="width:100%">Entrar a la sala</button></section>
      </div>
      ${message?'<div class="kaw-error" role="alert">'+esc(message)+'</div>':''}
      <section class="kaw-card"><b>¿Cómo se juega?</b><div class="kaw-grid" style="margin-top:10px"><div><b>1. Mira las imágenes de tus compañeros</b><p class="kaw-muted">Tu propia imagen permanece oculta para ti.</p></div><div><b>2. Prepara las pistas</b><p class="kaw-muted">Escribe pistas para las imágenes de los demás, nunca para la tuya.</p></div><div><b>3. Solicita pistas</b><p class="kaw-muted">Pide las pistas una a una e intenta adivinar tu imagen.</p></div><div><b>4. Gana tu enfrentamiento</b><p class="kaw-muted">Al acertar recibes 100 puntos internos. Los demás siguen jugando.</p></div></div></section>
    `);
  }
  function renderLobby(){
    const r=el(),room=state?.room,players=state?.players||[];if(!r||!room)return;
    lastSig=sig(state);
    r.innerHTML=shell(`
      <section class="kaw-card">
        <div class="kaw-row"><div><div class="kaw-muted">Código para compartir</div><div class="kaw-code">${esc(room.code)}</div></div><div class="kaw-actions"><button class="sec" onclick="kingoAdivinaCopiar()">Copiar código</button><button class="sec" onclick="kingoAdivinaSalir()">Salir</button></div></div>
        <p class="kaw-muted">Al iniciar se incluirán únicamente quienes sigan presentes en la sala. Los ausentes quedarán excluidos.</p>
        <div class="kaw-players">${players.map((p,i)=>'<span class="kaw-chip">'+(i===0?'👑 ':'👤 ')+esc(p.nombre)+'</span>').join('')}</div>
        <p class="kaw-muted">${players.length} de 4 participantes</p>
        ${room.is_creator?'<button type="button" onclick="kingoAdivinaIniciar()" '+(players.length<2?'disabled':'')+'>▶ Iniciar partida</button>':'<div class="kaw-hidden">Esperando a que el anfitrión inicie la partida.</div>'}
      </section>`);
  }
  function renderClues(){
    const r=el(),room=state.room,imgs=state.visible_images||[],players=state.players||[];if(!r)return;
    lastSig=sig(state);
    const cards=imgs.map(x=>{
      const hints=Array.isArray(x.mis_pistas)?x.mis_pistas:[];
      let fields='';
      for(let n=1;n<=Number(room.hints_limit||3);n++){
        const old=hints.find(h=>Number(h.numero)===n)?.texto||'';
        fields+='<label style="display:block;margin-top:7px">Pista '+n+'<textarea maxlength="180" id="kaw-hint-'+esc(x.propietario_cedula)+'-'+n+'" placeholder="Escribe una pista para esta persona">'+esc(old)+'</textarea></label>';
      }
      return '<article class="kaw-card"><b>Imagen de '+esc(x.propietario)+'</b><img class="kaw-image" src="'+esc(x.imagen_url)+'" alt="Imagen secreta de '+esc(x.propietario)+'">'+fields+'<button type="button" class="sec" style="margin-top:9px" onclick="kingoAdivinaGuardarPistas(\''+esc(x.propietario_cedula)+'\')">Guardar pistas</button></article>';
    }).join('');
    r.innerHTML=shell(`
      <section class="kaw-card"><div class="kaw-row"><div><div class="kaw-muted">Ronda ${room.round} de ${room.rounds_total}</div><h3>Prepara las pistas</h3><p class="kaw-muted">Puedes ver las imágenes de tus compañeros, pero no la tuya. Cada persona escribe pistas para las demás.</p></div><span class="kaw-chip">Tu imagen está oculta</span></div>
      <div class="kaw-progress" style="margin:10px 0"><i style="width:100%"></i></div>
      ${room.is_creator?'<button type="button" onclick="kingoAdivinaIniciarAdivinanzas()">Comenzar a adivinar →</button>':'<div class="kaw-hidden">El anfitrión iniciará la fase de adivinanzas cuando estén listas las pistas.</div>'}
      </section>
      <div class="kaw-grid">${cards||'<div class="kaw-card">No hay imágenes de compañeros disponibles.</div>'}</div>
      <section class="kaw-card"><b>Participantes</b><div class="kaw-players">${players.map(p=>'<span class="kaw-chip">'+esc(p.nombre)+'</span>').join('')}</div></section>`);
  }
  function renderGuess(){
    const r=el(),room=state.room,me=state.my_result||{},players=state.players||[],hints=state.my_requested_hints||[];
    if(!r)return;lastSig=sig(state);
    const solved=!!me.resuelto_en&&!!me.adivino;
    const failed=!!me.resuelto_en&&!me.adivino;
    r.innerHTML=shell(`
      <section class="kaw-card">
        <div class="kaw-row"><div><div class="kaw-muted">Ronda ${room.round} de ${room.rounds_total}</div><h3>¿Quién soy?</h3><p class="kaw-muted">Tu imagen secreta no se muestra en esta pantalla. Solicita las pistas que prepararon tus compañeros.</p></div><div class="kaw-timer" id="kaw-timer">--:--</div></div>
        <div class="kaw-hidden"><div style="font-size:2.4rem">🖼️❔</div><b>Tu imagen secreta</b><p class="kaw-muted">Solo tus compañeros pueden verla.</p></div>
        <div class="kaw-actions" style="margin:12px 0"><button type="button" class="sec" onclick="kingoAdivinaPedirPista()" ${solved||failed?'disabled':''}>＋ Solicitar pista</button><span class="kaw-muted">${hints.length} de ${room.hints_limit} pistas solicitadas</span></div>
        <div id="kaw-hints">${hints.map(h=>'<div class="kaw-hint"><b>Pista '+Number(h.numero)+':</b> '+esc(h.texto)+'</div>').join('')}</div>
        ${solved?'<div class="kaw-status"><b>¡Lo adivinaste!</b><br>Ganaste tu enfrentamiento: +100 puntos internos de juego. La ronda continúa para los demás.</div>':failed?'<div class="kaw-error">Se terminó el tiempo. Esta ronda queda registrada como no acertada.</div>':'<label for="kaw-answer">Tu respuesta</label><input id="kaw-answer" maxlength="180" placeholder="¿Qué crees que eres?"><button type="button" onclick="kingoAdivinaResponder()">Comprobar respuesta</button>'}
      </section>
      <section class="kaw-card"><b>Estado de la ronda</b><div class="kaw-players">${players.map(p=>'<span class="kaw-chip">'+(p.resuelto?(p.adivino?'✓ ':'⌛ '):'… ')+esc(p.nombre)+'</span>').join('')}</div><p class="kaw-muted">Cuando alguien acierta, termina únicamente su enfrentamiento. Los demás continúan hasta acertar o agotar el tiempo.</p></section>
      <section class="kaw-card"><b>Tu resultado acumulado</b><div class="kaw-grid"><div><strong>${Number(state.summary?.rondas_ganadas)||0}</strong><div class="kaw-muted">Rondas ganadas</div></div><div><strong>${Number(state.summary?.puntos_internos)||0}</strong><div class="kaw-muted">Puntos internos</div></div><div><strong>${Number(state.summary?.puntos_kingo)||0}</strong><div class="kaw-muted">Puntos KINGO</div></div></div></section>`);
    updateTimer();
  }
  function renderFinished(){
    const r=el(),players=state.players||[],summary=state.summary||{};if(!r)return;lastSig=sig(state);
    r.innerHTML=shell('<section class="kaw-card"><h3>🏆 Partida finalizada</h3><p>La partida terminó. Este es el resultado de tu participación:</p><div class="kaw-grid"><div><b>'+Number(summary.rondas_ganadas||0)+'</b><div class="kaw-muted">Rondas ganadas</div></div><div><b>'+Number(summary.puntos_internos||0)+'</b><div class="kaw-muted">Puntos internos</div></div><div><b>'+Number(summary.puntos_kingo||0)+'</b><div class="kaw-muted">Puntos KINGO</div></div></div><div class="kaw-players">'+players.map(p=>'<span class="kaw-chip">'+esc(p.nombre)+': '+(p.adivino?'acertó':'sin acierto')+'</span>').join('')+'</div><button type="button" class="sec" onclick="kingoAdivinaSalir()">Volver a Sala de juegos</button></section>');
  }
  function render(){
    if(!state)return;
    if(state.room.status==='lobby')renderLobby();
    else if(state.room.status==='finalizada')renderFinished();
    else if(state.room.round_status==='pistas')renderClues();
    else renderGuess();
  }
  async function refresh(force=false){
    if(!roomId||busy)return;
    const c=credentials();
    try{
      const next=await rpc('kingo_adivina_estado',{...c,p_partida:roomId});
      state=next;
      if(force||sig(next)!==lastSig)render();
      active=next.room.status==='jugando';
    }catch(e){if(!state)lobby(e.message);else showError(e.message);}
  }
  function showError(message){
    const r=el();if(!r)return;
    let box=$('kaw-error',r);if(!box){box=document.createElement('div');box.id='kaw-error';box.className='kaw-error';r.appendChild(box);}
    box.textContent=message||'No se pudo completar la acción.';
  }
  function startTimers(){
    if(poll)clearInterval(poll);poll=setInterval(()=>refresh(false),2500);
    if(clock)clearInterval(clock);clock=setInterval(updateTimer,500);
  }
  function updateTimer(){
    const e=$('kaw-timer');if(!e||!state?.room?.ends_at)return;
    const left=Math.max(0,Math.ceil((Date.parse(state.room.ends_at)-Date.now())/1000));
    e.textContent=Math.floor(left/60)+':'+String(left%60).padStart(2,'0');
  }
  async function action(name,args,force=true){
    if(busy)return;
    busy=true;
    try{const result=await rpc(name,{...credentials(),...args});if(result?.room){state=result;render();}else if(force)await refresh(true);return result;}
    catch(e){showError(e.message);throw e;}
    finally{busy=false;}
  }
  async function create(){try{const x=await action('kingo_adivina_crear_sala',{},false);remember(x.id);await refresh(true);startTimers();}catch(e){}}
  async function join(){const code=$('kaw-code')?.value?.trim().toUpperCase();if(!code)return showError('Escribe el código de la sala.');try{const x=await action('kingo_adivina_unirse_sala',{p_codigo:code},false);remember(x.id);await refresh(true);startTimers();}catch(e){}}
  async function start(){if(!roomId)return;try{await action('kingo_adivina_iniciar',{p_partida:roomId});}catch(e){}}
  async function startGuessing(){if(!roomId)return;try{await action('kingo_adivina_iniciar_adivinanzas',{p_partida:roomId});}catch(e){}}
  async function saveHints(owner){
    if(!roomId)return;
    try{
      for(let n=1;n<=Number(state?.room?.hints_limit||3);n++){
        const value=$('kaw-hint-'+owner+'-'+n)?.value?.trim()||'';
        if(value)await rpc('kingo_adivina_guardar_pista',{...credentials(),p_partida:roomId,p_propietario:owner,p_numero:n,p_texto:value});
      }
      await refresh(true);
    }catch(e){showError(e.message);}
  }
  async function askHint(){
    if(!roomId)return;
    try{const x=await action('kingo_adivina_solicitar_pista',{p_partida:roomId},false);if(x?.texto){state.my_requested_hints=[...(state.my_requested_hints||[]),x];render();}}catch(e){}
  }
  async function answer(){
    const value=$('kaw-answer')?.value?.trim();if(!value)return showError('Escribe una respuesta antes de comprobar.');
    try{const x=await action('kingo_adivina_adivinar',{p_partida:roomId,p_respuesta:value},false);await refresh(true);if(!x?.correcta)showError((x?.mensaje||'No es correcto.')+(x?.penalizacion?' Penalización: '+x.penalizacion+' puntos internos.':''));}catch(e){}
  }
  async function copyCode(){try{await navigator.clipboard.writeText(state?.room?.code||'');}catch(e){showError('No se pudo copiar el código.');}}
  async function leave(){
    const oldId=roomId;
    try{if(oldId)await rpc('kingo_adivina_salir',{...credentials(),p_partida:oldId});}catch(e){}
    if(poll)clearInterval(poll);if(clock)clearInterval(clock);poll=clock=null;
    remember(null);state=null;active=false;lobby();
  }
  async function checkAvailability(){
    try{
      const available=await rpc('kingo_adivina_disponibilidad',{});
      const button=document.querySelector('[data-kg-game="adivina"]');
      if(button)button.hidden=!available?.activo;
      return !!available?.activo;
    }catch(e){
      const button=document.querySelector('[data-kg-game="adivina"]');
      if(button)button.hidden=true;
      return false;
    }
  }
  async function init(){
    style();const r=el();if(!r)return;
    const c=ctx();if(!c?.S?.ced){lobby('Inicia sesión para jugar.');return;}
    const saved=(()=>{try{return localStorage.getItem(KEY);}catch(e){return null;}})();
    if(saved){roomId=saved;await refresh(true);if(state){startTimers();return;}remember(null);}
    try{
      const available=await rpc('kingo_adivina_disponibilidad',{});
      const button=document.querySelector('[data-kg-game="adivina"]');
      if(button)button.hidden=!available?.activo;
      if(!available?.activo){lobby('Este juego todavía no está publicado por administración.');return;}
    }catch(e){lobby('No pudimos verificar si el juego está disponible. Inténtalo nuevamente.');return;}
    lobby();
  }
  function pause(){if(poll)clearInterval(poll);if(clock)clearInterval(clock);poll=clock=null;}
  function isActive(){return !!(active&&state?.room?.status==='jugando');}

  async function compressImage(file){
    if(!file||!/^image\/(png|jpeg|webp)$/.test(file.type))throw new Error('Selecciona una imagen PNG, JPG o WebP.');
    if(file.size>12*1024*1024)throw new Error('La imagen supera 12 MB.');
    const data=await new Promise((resolve,reject)=>{const reader=new FileReader();reader.onerror=()=>reject(new Error('No se pudo leer la imagen.'));reader.onload=()=>{const img=new Image();img.onerror=()=>reject(new Error('El archivo no es una imagen válida.'));img.onload=()=>{const scale=Math.min(1,640/Math.max(img.naturalWidth,img.naturalHeight));const c=document.createElement('canvas');c.width=Math.max(1,Math.round(img.naturalWidth*scale));c.height=Math.max(1,Math.round(img.naturalHeight*scale));const x=c.getContext('2d');if(!x)return reject(new Error('No se pudo optimizar la imagen.'));x.drawImage(img,0,0,c.width,c.height);try{resolve(c.toDataURL('image/webp',.78));}catch(e){reject(e);}};img.src=reader.result;};reader.readAsDataURL(file);});
    if(data.length>480000)throw new Error('La imagen optimizada pesa demasiado. Usa una imagen más sencilla.');
    return data;
  }
  async function adminMount(host){
    if(!host||!ctx()?.S?.a)return;
    let box=$('kaw-admin-card',host);if(!box){box=document.createElement('section');box.id='kaw-admin-card';box.className='card';host.appendChild(box);}
    try{
      const a=await rpc('kingo_adivina_admin_estado',{p_admin:ctx().S.clave});
      const c=a.config||{};
      box.innerHTML=`
        <h2 style="margin-top:0">🕵️ ¿Adivina quién soy? · Configuración</h2>
        <p class="mute">Administra el tiempo, las rondas, las pistas y la recompensa. Las imágenes se asignan aleatoriamente al iniciar cada ronda.</p>
        <div class="kaw-admin-grid">
          <label><input id="kaw-active" type="checkbox" ${c.activo?'checked':''}> Juego publicado para usuarios</label>
          <label>Tiempo por ronda (segundos)<input id="kaw-duration" type="number" min="60" max="900" value="${Number(c.duracion_segundos)||300}"></label>
          <label>Rondas por partida<input id="kaw-rounds" type="number" min="1" max="5" value="${Number(c.rondas_por_partida)||1}"></label>
          <label>Pistas máximas por jugador<input id="kaw-hints-limit" type="number" min="1" max="3" value="${Number(c.pistas_por_jugador)||3}"></label>
          <label>Penalización por respuesta incorrecta<input id="kaw-penalty" type="number" min="0" max="100" value="${Number(c.penalizacion_error)||0}"></label>
          <label>Recompensa KINGO por ronda ganada<input id="kaw-reward" type="number" min="0" max="100000" value="${Number(c.recompensa_kingo_por_ronda)||0}"></label>
          <label>Tope KINGO por partida (vacío = sin tope)<input id="kaw-cap" type="number" min="0" max="1000000" value="${c.tope_kingo_partida??''}"></label>
        </div>
        <button type="button" onclick="kingoAdivinaAdminSaveConfig()">Guardar configuración</button><span id="kaw-admin-status" class="mute" style="margin-left:8px" role="status"></span>
        <hr style="border:0;border-top:1px solid var(--line);margin:16px 0">
        <h3>Catálogo de imágenes</h3><p class="mute">Carga imágenes que puedan asignarse como elementos secretos. La respuesta y sus alias nunca se envían al jugador que debe adivinar.</p>
        <div class="kaw-admin-grid">
          <label>Nombre de referencia<input id="kaw-img-title" maxlength="100" placeholder="Ej. Animal 01"></label>
          <label>Respuesta correcta<input id="kaw-img-answer" maxlength="100" placeholder="Ej. Elefante"></label>
          <label>Sinónimos / respuestas alternativas<input id="kaw-img-alias" maxlength="300" placeholder="Ej. paquidermo, elefante africano"></label>
          <label>Imagen (PNG, JPG o WebP)<input id="kaw-img-file" type="file" accept="image/png,image/jpeg,image/webp" onchange="kingoAdivinaAdminPreview(this.files[0])"></label>
        </div><div id="kaw-img-preview" style="display:none;margin:8px 0"><img id="kaw-img-preview-image" alt="Vista previa" style="max-width:220px;max-height:140px;object-fit:contain;border-radius:8px"><div id="kaw-img-file-status" class="mute"></div></div>
        <button type="button" onclick="kingoAdivinaAdminSaveImage()">＋ Agregar imagen al catálogo</button>
        <div id="kaw-img-list" style="margin-top:12px">${(a.imagenes||[]).map(img=>'<div class="kaw-row" style="padding:8px 0;border-top:1px solid var(--line)"><span>'+esc(img.titulo)+' · '+(img.activa?'Activa':'Oculta')+'</span><span class="kaw-actions"><button class="sec" onclick="kingoAdivinaAdminToggleImage(\''+img.id+'\','+(!img.activa)+')">'+(img.activa?'Ocultar':'Activar')+'</button><button class="sec" onclick="kingoAdivinaAdminDeleteImage(\''+img.id+'\')">Eliminar</button></span></div>').join('')||'<p class="mute">Aún no hay imágenes.</p>'}</div>`;
    }catch(e){box.innerHTML='<p class="err">No se pudo cargar la configuración: '+esc(e.message)+'</p>';}
  }
  async function adminSaveConfig(){
    const c=ctx();if(!c?.S?.a)return;
    const cap=$('kaw-cap')?.value.trim();
    try{
      await rpc('kingo_adivina_admin_config_guardar',{p_admin:c.S.clave,p_activo:!!$('kaw-active')?.checked,
        p_duracion_segundos:Number($('kaw-duration')?.value),p_rondas:Number($('kaw-rounds')?.value),p_pistas:Number($('kaw-hints-limit')?.value),
        p_penalizacion:Number($('kaw-penalty')?.value),p_recompensa_kingo:Number($('kaw-reward')?.value),p_tope_kingo:cap===''?null:Number(cap)});
      const s=$('kaw-admin-status');if(s)s.textContent='Configuración guardada.';
    }catch(e){const s=$('kaw-admin-status');if(s)s.textContent=e.message;}
  }
  async function adminPreview(file){
    try{adminImage=await compressImage(file);const img=$('kaw-img-preview-image');if(img)img.src=adminImage;$('kaw-img-preview').style.display='block';$('kaw-img-file-status').textContent='Imagen lista.';}catch(e){adminImage=null;const s=$('kaw-img-file-status');if(s)s.textContent=e.message;}
  }
  async function adminSaveImage(){
    const c=ctx(),title=$('kaw-img-title')?.value.trim(),answer=$('kaw-img-answer')?.value.trim();
    if(!title||!answer||!adminImage){const s=$('kaw-img-file-status');if(s)s.textContent='Completa el nombre, la respuesta y selecciona una imagen.';return;}
    try{
      await rpc('kingo_adivina_admin_imagen_guardar',{p_admin:c.S.clave,p_id:null,p_titulo:title,p_respuesta:answer,
        p_alias:($('kaw-img-alias')?.value||'').split(',').map(x=>x.trim()).filter(Boolean),p_imagen_url:adminImage,p_activa:true});
      adminImage=null;await adminMount($('sj-admin-content')); 
    }catch(e){const s=$('kaw-img-file-status');if(s)s.textContent=e.message;}
  }
  async function adminToggleImage(id,activeFlag){
    const c=ctx();try{
      const a=await rpc('kingo_adivina_admin_estado',{p_admin:c.S.clave});
      const img=(a.imagenes||[]).find(x=>x.id===id);if(!img)return;
      await rpc('kingo_adivina_admin_imagen_guardar',{p_admin:c.S.clave,p_id:id,p_titulo:img.titulo,p_respuesta:img.respuesta,p_alias:img.alias_respuestas,p_imagen_url:img.imagen_url,p_activa:activeFlag});
      await adminMount($('sj-admin-content'));
    }catch(e){alert(e.message);}
  }
  async function adminDeleteImage(id){
    const c=ctx();if(!confirm('¿Eliminar u ocultar esta imagen?'))return;
    try{await rpc('kingo_adivina_admin_imagen_eliminar',{p_admin:c.S.clave,p_id:id});await adminMount($('sj-admin-content'));}catch(e){alert(e.message);}
  }

  window.kingoAdivinaInit=init;window.kingoAdivinaPause=pause;window.kingoAdivinaIsActive=isActive;window.kingoAdivinaCheckAvailability=checkAvailability;
  window.kingoAdivinaCrear=create;window.kingoAdivinaUnirse=join;window.kingoAdivinaIniciar=start;
  window.kingoAdivinaIniciarAdivinanzas=startGuessing;window.kingoAdivinaGuardarPistas=saveHints;
  window.kingoAdivinaPedirPista=askHint;window.kingoAdivinaResponder=answer;window.kingoAdivinaCopiar=copyCode;window.kingoAdivinaSalir=leave;
  window.kingoAdivinaAdminMount=adminMount;window.kingoAdivinaAdminSaveConfig=adminSaveConfig;
  window.kingoAdivinaAdminPreview=adminPreview;window.kingoAdivinaAdminSaveImage=adminSaveImage;
  window.kingoAdivinaAdminToggleImage=adminToggleImage;window.kingoAdivinaAdminDeleteImage=adminDeleteImage;
})();