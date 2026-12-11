/* KinGo · Simón Dice — recorrido único con checkpoints por pregunta aleatoria */
(function(){
  const $=id=>document.getElementById(id);
  const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const context=()=>window.getSalaJuegosContext?.();
  let state=null,admin=null,hintsShown=0,answerBusy=false;
  const style=()=>{
    if($('sd-style'))return;
    const s=document.createElement('style');s.id='sd-style';
    s.textContent=`
      .sd-shell{color:#f2f6ff;background:radial-gradient(ellipse at 15% 0%,#25305b 0,transparent 42%),radial-gradient(ellipse at 90% 90%,#163e48 0,transparent 40%),linear-gradient(145deg,#080d1d,#11182b 58%,#0a1722);border:1px solid #354264;border-radius:22px;padding:clamp(16px,3vw,28px);box-shadow:0 18px 55px #0006;overflow:hidden}
      .sd-eyebrow{color:#8de8dc;font-size:.72rem;font-weight:900;letter-spacing:.2em;text-transform:uppercase}
      .sd-title{font-size:clamp(1.8rem,5vw,3rem);font-weight:900;letter-spacing:-.05em;color:#fff;margin:4px 0}
      .sd-sub{color:#b7c5dc;max-width:680px}
      .sd-track{display:flex;gap:6px;margin:20px 0;flex-wrap:wrap}
      .sd-dot{height:7px;flex:1;min-width:14px;border-radius:10px;background:#33415c}
      .sd-dot.done{background:#62e6bd;box-shadow:0 0 14px #62e6bd55}.sd-dot.now{background:#8b7bff;box-shadow:0 0 14px #8b7bff88}
      .sd-panel{background:#121d33dd;border:1px solid #344563;border-radius:16px;padding:18px;margin-top:14px}
      .sd-kicker{color:#8e9fbd;font-size:.72rem;letter-spacing:.14em;text-transform:uppercase;font-weight:800}
      .sd-stage{font-size:1.35rem;font-weight:850;color:#fff;margin:4px 0 8px}
      .sd-question{font-size:1.08rem;color:#fff;font-weight:750;line-height:1.5}
      .sd-shell input,.sd-shell textarea{background:#0b1427!important;border:1px solid #405170!important;color:#f7f9ff!important;border-radius:11px!important}
      .sd-btn{background:linear-gradient(110deg,#7d70ff,#35cdb8)!important;color:#071426!important;font-weight:900!important;border:0!important;box-shadow:0 7px 22px #35cdb833}
      .sd-btn:disabled{opacity:.55;cursor:not-allowed}
      .sd-ghost{background:#202d48!important;border:1px solid #405170!important;color:#d9e5fa!important}
      .sd-hint{padding:10px 12px;border:1px dashed #526487;border-radius:10px;color:#cbd8ef;margin:7px 0;background:#111b30}
      .sd-status{min-height:24px;color:#9fe9d5;font-weight:750;margin-top:9px}.sd-error{color:#ff9baf}
      .sd-admin-stage{border:1px solid #344563;border-radius:14px;padding:16px;margin:12px 0;background:#111b30}
      .sd-admin-stage label{display:block;color:#aebdd6;font-size:.84rem;font-weight:750;margin-top:10px}
      .sd-admin-stage textarea{min-height:76px}
      .sd-admin-section{border:1px solid #344563;border-radius:15px;margin:12px 0;background:#101a2e;overflow:hidden}
      .sd-admin-section>summary{cursor:pointer;list-style:none;padding:15px 17px;font-weight:850;color:#f4f7ff;display:flex;gap:10px;align-items:center}
      .sd-admin-section>summary::-webkit-details-marker{display:none}
      .sd-admin-section>summary:after{content:"＋";margin-left:auto;color:#8de8dc;font-size:1.15rem}
      .sd-admin-section[open]>summary:after{content:"−"}
      .sd-admin-section[open]>summary{border-bottom:1px solid #344563;background:#17233b}
      .sd-admin-section-body{padding:15px 17px}
      .sd-admin-help{color:#9fb0ca;font-size:.84rem;line-height:1.5;margin:5px 0 12px}
      .sd-admin-summary{padding:12px 14px;border-radius:12px;background:#0b1427;border:1px solid #344563;color:#c6d4e9;font-size:.86rem;line-height:1.55}
      .sd-admin-question-title{font-size:.88rem;color:#dce7f7;font-weight:800}
      @media(max-width:650px){.sd-admin-section>summary{padding:13px}.sd-admin-section-body{padding:12px}.sd-admin-stage{padding:12px}}
      .sd-complete{text-align:center;padding:30px 10px}.sd-complete strong{font-size:2rem;color:#9df3d8;display:block}
      @media(max-width:560px){.sd-shell{border-radius:15px;padding:14px}.sd-track{gap:4px}.sd-panel{padding:14px}.sd-question-row{grid-template-columns:1fr!important}.sd-admin-stage>.row{align-items:flex-start;flex-wrap:wrap}.sd-admin-stage>.row .row{flex-wrap:wrap}}
    `;
    document.head.appendChild(s);
  };
  function addUserMarkup(html){return String(html||'');}
  function addAdminMarkup(html){const out=String(html||'');return out.includes('id="sd-admin-root"')?out:out+'<div id="sd-admin-root"></div>';}
  const oldUserHtml=window.salaJuegosHtml,oldAdminHtml=window.salaJuegosAdminHtml;
  if(oldUserHtml)window.salaJuegosHtml=function(){return addUserMarkup(oldUserHtml());};
  if(oldAdminHtml)window.salaJuegosAdminHtml=function(){return addAdminMarkup(oldAdminHtml());};
  const oldSelect=window.salaJuegosSelectGame;
  window.salaJuegosSelectGame=function(which){
    if(which!=='simon'){document.getElementById('sj-game-simon')?.setAttribute('hidden','');oldSelect?.(which);return;}
    oldSelect?.('flappy');window.kingoSalaJuegosSeleccion='simon';
    const f=$('sj-game-flappy'),d=$('kingo-dibujo-root'),s=$('sj-game-simon');
    if(f)f.hidden=true;if(d)d.hidden=true;if(s)s.hidden=false;
    document.querySelectorAll('[data-kg-game]').forEach(b=>b.classList.toggle('on',b.getAttribute('data-kg-game')==='simon'));
    window.salaJuegosPauseIfRunning?.();window.kingoDibujoPause?.();
    loadUser();
  };
  const oldInit=window.salaJuegosInit;
  window.salaJuegosInit=async function(){await oldInit?.();if(window.kingoSalaJuegosSeleccion==='simon')loadUser();};
  const oldAdminInit=window.salaJuegosAdminInit;
  window.salaJuegosAdminInit=async function(){await oldAdminInit?.();const host=$('sj-admin-content');if(host&&!$('sd-admin-root'))host.insertAdjacentHTML('beforeend','<div id="sd-admin-root"></div>');loadAdmin();};
  async function rpc(name,args){if(typeof window.rpc!=='function')throw new Error('No se pudo conectar con KinGo. Recarga e inténtalo de nuevo.');return window.rpc(name,args);}
  async function loadUser(){
    style();const root=$('sd-user-root');if(!root)return;
    const c=context();if(!c?.S?.ced){root.innerHTML='<div class="sd-shell">Inicia sesión para continuar.</div>';return;}
    root.innerHTML='<div class="sd-shell"><span class="sd-eyebrow">KIN GO · RETO DE LÓGICA</span><div class="sd-title">Simón Dice</div><p class="sd-sub">Preparando tu recorrido…</p></div>';
    try{state=await rpc('simon_dice_usuario_estado',{p_ced:c.S.ced,p_clave:c.S.clave});hintsShown=0;renderUser();}
    catch(e){root.innerHTML='<div class="sd-shell"><span class="sd-eyebrow">SIMÓN DICE</span><div class="sd-title">Un reto para descubrir</div><p class="sd-sub sd-error">'+esc(e.message)+'</p></div>';}
  }
  function renderUser(){
    const root=$('sd-user-root');if(!root)return;
    if(!state?.activo){root.innerHTML='<div class="sd-shell"><span class="sd-eyebrow">KIN GO · NUEVO DESAFÍO</span><div class="sd-title">Simón Dice</div><p class="sd-sub">Simón todavía no ha publicado un recorrido. Vuelve pronto.</p></div>';return;}
    const total=Number(state.total_etapas)||0,done=state.completado;
    if(done){root.innerHTML='<div class="sd-shell sd-complete"><span class="sd-eyebrow">MISIÓN COMPLETADA</span><strong>¡Lo lograste!</strong><p class="sd-sub">Superaste todos los checkpoints de '+esc(state.titulo)+'.</p><div style="font-size:2.2rem;font-weight:900;color:#fff">+'+Number(state.puntos||0)+' pts</div><p class="sd-sub">Tu recompensa quedó registrada en el ranking.</p></div>';return;}
    const i=Number(state.etapa_actual)||0,stage=state.etapa||{},hints=Array.isArray(stage.pistas)?stage.pistas:[];
    const dots=Array.from({length:total},(_,n)=>'<i class="sd-dot '+(n<i?'done':n===i?'now':'')+'"></i>').join('');
    const shown=hints.slice(0,hintsShown).map((h,n)=>'<div class="sd-hint"><b>Pista '+(n+1)+'</b><br>'+esc(h)+'</div>').join('');
    root.innerHTML='<div class="sd-shell"><span class="sd-eyebrow">KIN GO · DESAFÍO EN UNA SOLA RONDA</span><div class="sd-title">'+esc(state.titulo)+'</div><p class="sd-sub">'+esc(state.introduccion||'Sigue las instrucciones, descubre las pistas y supera cada checkpoint.')+'</p><div class="sd-track">'+dots+'</div><div class="row"><span class="sd-kicker">CHECKPOINT '+(i+1)+' / '+total+'</span><span class="sd-kicker">'+Math.round(i/Math.max(total,1)*100)+'% COMPLETADO</span></div><div class="sd-panel"><div class="sd-stage">'+esc(stage.titulo)+'</div><p class="sd-sub">'+esc(stage.objetivo)+'</p><div class="sd-kicker" style="margin:18px 0 7px">PREGUNTA PERSONALIZADA PARA TI</div><div class="sd-question">'+esc(state.pregunta)+'</div><label for="sd-answer" class="sd-kicker" style="display:block;margin-top:14px">Tu respuesta</label><input id="sd-answer" type="text" maxlength="300" placeholder="Escribe tu respuesta…" autocomplete="off" '+(state.respondio_correcto?'disabled':'')+'><div class="row" style="justify-content:flex-start"><button class="sd-btn" type="button" id="sd-submit" onclick="simonDiceAnswer()" '+(state.respondio_correcto?'disabled':'')+'>Comprobar respuesta</button>'+(state.respondio_correcto?'<button class="sd-btn" type="button" onclick="simonDiceCheckpoint()">Confirmar checkpoint →</button>':'')+'</div><div id="sd-status" class="sd-status" role="status">'+(state.respondio_correcto?'¡Correcto! Confirma el checkpoint para continuar.':'')+'</div></div><div class="sd-panel"><div class="row"><b>Banco de pistas</b><span class="sd-kicker">'+Math.min(hintsShown,hints.length)+' / '+hints.length+' reveladas</span></div>'+shown+(hintsShown<hints.length?'<button type="button" class="sd-ghost" style="margin-top:8px" onclick="simonDiceHint()">Revelar siguiente pista</button>':'<p class="sd-sub">Ya descubriste todas las pistas disponibles.</p>')+'</div><p class="sd-sub" style="margin:14px 2px 0">Recompensa al completar todo el recorrido: <b style="color:#a4f2dd">'+Number(state.puntos||0)+' puntos</b>. El avance se guarda automáticamente.</p></div>';
    $('sd-answer')?.addEventListener('keydown',e=>{if(e.key==='Enter')window.simonDiceAnswer();});
  }
  window.simonDiceHint=()=>{if(state?.etapa?.pistas?.length>hintsShown){hintsShown++;renderUser();}};
  window.simonDiceAnswer=async function(){
    if(answerBusy)return;const input=$('sd-answer'),status=$('sd-status'),button=$('sd-submit'),c=context();
    if(!input?.value.trim()){if(status)status.textContent='Escribe tu respuesta antes de comprobar.';return;}
    answerBusy=true;if(button){button.disabled=true;button.textContent='Comprobando…';}
    try{const r=await rpc('simon_dice_responder',{p_ced:c.S.ced,p_clave:c.S.clave,p_respuesta:input.value});if(r.correcta){state.respondio_correcto=true;renderUser();}else{if(status)status.textContent=r.mensaje||'Inténtalo de nuevo.';if(status)status.classList.add('sd-error');if(button){button.disabled=false;button.textContent='Volver a intentar';}}}
    catch(e){if(status)status.textContent=e.message;if(button){button.disabled=false;button.textContent='Reintentar';}}
    finally{answerBusy=false;}
  };
  window.simonDiceCheckpoint=async function(){
    const c=context(),root=$('sd-user-root');try{const r=await rpc('simon_dice_confirmar_checkpoint',{p_ced:c.S.ced,p_clave:c.S.clave});if(r.completado){state={...state,completado:true,puntos:r.puntos};renderUser();}else await loadUser();}
    catch(e){const st=$('sd-status');if(st)st.textContent=e.message;}
  };
  async function loadAdmin(){
    style();const root=$('sd-admin-root');if(!root)return;const c=context();if(!c?.S?.a)return;
    root.innerHTML='<div class="card"><p class="mute">Cargando Simón Dice…</p></div>';
    try{admin=await rpc('simon_dice_admin_estado',{p_admin:c.S.clave});renderAdmin();}
    catch(e){root.innerHTML='<div class="card err">No se pudo cargar Simón Dice: '+esc(e.message)+'</div>';}
  }
  function renderAdmin(){
    const root=$('sd-admin-root');if(!root)return;
    const stages=Array.isArray(admin?.etapas)?admin.etapas:[];
    root.innerHTML='<div class="sd-shell"><span class="sd-eyebrow">CENTRO DE CONTROL · SALA DE JUEGOS</span><div class="sd-title">⚡ Simón Dice</div><p class="sd-sub">Diseña el reto que resolverán los usuarios. Configura primero la publicación y la recompensa; después define los objetivos, pistas y preguntas en el orden en que deben superarlos.</p><div class="sd-admin-summary"><b>Cómo se juega:</b> el usuario avanza por cada checkpoint, lee su objetivo, descubre pistas y responde una pregunta asignada. Los puntos se entregan al completar todo el recorrido.</div><div class="row" style="margin:12px 0;gap:8px;flex-wrap:wrap"><span class="sd-admin-pill">VERSIÓN '+Number(admin.version||1)+'</span><span class="sd-admin-pill">'+stages.length+' objetivos</span></div><details class="sd-admin-section" open><summary>1. Información y publicación</summary><div class="sd-admin-section-body"><p class="sd-admin-help">El nombre y la introducción son lo primero que verá el usuario. Activa la publicación para mostrar el juego en la Sala de juegos.</p><label>Nombre del desafío</label><input id="sd-title-admin" maxlength="100" value="'+esc(admin.titulo||'Simón Dice')+'" placeholder="Ej. El misterio del laboratorio"><label>Historia o instrucciones iniciales</label><textarea id="sd-intro-admin" rows="3" maxlength="1200" placeholder="Explica el contexto del reto y cómo empezar…">'+esc(admin.introduccion||'')+'</textarea><label style="display:flex;align-items:center;gap:8px;margin-top:12px"><input id="sd-active-admin" type="checkbox" style="width:auto;margin:0" '+(admin.activo?'checked':'')+'> <b>Publicar y mostrar a los usuarios</b></label><small class="sd-admin-help">Puedes ocultar el juego sin borrar los objetivos configurados.</small></div></details><details class="sd-admin-section" open><summary>2. Recompensa y reglas</summary><div class="sd-admin-section-body"><label for="sd-points-admin">Puntos por completar todos los checkpoints</label><input id="sd-points-admin" type="number" min="0" max="100000" step="1" value="'+Number(admin.puntos||0)+'"><p class="sd-admin-help">La recompensa se entrega cuando el usuario termina todos los objetivos. No se otorgan estos puntos por cada paso individual.</p></div></details><details class="sd-admin-section" open><summary>3. Objetivos y checkpoints ('+stages.length+')</summary><div class="sd-admin-section-body"><p class="sd-admin-help">Cada checkpoint es un objetivo obligatorio. Describe qué debe lograr el usuario, añade pistas progresivas y prepara preguntas con su respuesta correcta. El orden de arriba hacia abajo será el orden del juego.</p><div class="row" style="justify-content:flex-start;margin:10px 0"><button class="sd-btn" type="button" onclick="simonDiceAddStage()">＋ Añadir objetivo / checkpoint</button></div><div id="sd-stage-list">'+stages.map(stageHtml).join('')+'</div><div class="sd-admin-summary"><b>Revisión antes de publicar:</b> cada objetivo debe tener nombre, explicación y al menos una pregunta con respuesta. Añade preguntas suficientes para los participantes esperados.</div></div></details><div class="row" style="margin-top:16px;gap:10px;flex-wrap:wrap"><span class="sd-sub">Guarda para aplicar los cambios a la versión publicada.</span><button class="sd-btn" type="button" id="sd-save-admin" onclick="simonDiceSaveAdmin()">Guardar cambios y publicar</button></div><div id="sd-admin-status" class="sd-status" role="status" aria-live="polite"></div></div>';
  }
  function questionHtml(q={}){
    return '<div class="sd-question-row" data-sd-question style="display:grid;grid-template-columns:minmax(0,1.6fr) minmax(120px,1fr) auto;gap:8px;align-items:center;margin:8px 0"><input data-q="pregunta" maxlength="300" placeholder="Escribe la pregunta" value="'+esc(q.pregunta||'')+'"><input data-q="respuesta" maxlength="160" placeholder="Respuesta correcta" value="'+esc(q.respuesta||'')+'"><button class="sd-ghost" type="button" onclick="simonDiceRemoveQuestion(this)" aria-label="Eliminar pregunta">×</button></div>';
  }
  function stageHtml(s={},i=0){
    const questions=(s.preguntas||[]).map(questionHtml).join('');
    return '<div class="sd-admin-stage" data-sd-stage><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><div><span class="sd-admin-pill">PASO '+(i+1)+'</span><b style="display:block;margin-top:6px">Objetivo '+(i+1)+'</b></div><span class="row" style="gap:5px;flex-wrap:wrap"><button class="sd-ghost" type="button" onclick="simonDiceMoveStage(this,-1)">↑ Subir</button><button class="sd-ghost" type="button" onclick="simonDiceMoveStage(this,1)">↓ Bajar</button><button class="sd-ghost" type="button" onclick="simonDiceRemoveStage(this)">Eliminar</button></span></div><label>Nombre corto del objetivo</label><input data-field="titulo" maxlength="100" value="'+esc(s.titulo||'')+'" placeholder="Ej. Descubre la clave del laboratorio"><label>¿Qué debe lograr o descubrir el usuario?</label><textarea data-field="objetivo" rows="3" maxlength="700" placeholder="Describe el reto con claridad. Ej.: identifica el elemento que permite resolver el acertijo…">'+esc(s.objetivo||'')+'</textarea><small class="sd-admin-help">Este objetivo será visible para el usuario. Explica qué debe conseguir, sin revelar la respuesta.</small><label>¿Qué pistas puede revelar Simón? (una por línea, de la más sutil a la más clara)</label><textarea data-field="pistas" rows="3" placeholder="Pista 1: orienta sin revelar la respuesta&#10;Pista 2: da una señal más concreta">'+esc((s.pistas||[]).join('\\n'))+'</textarea><div class="row" style="margin:14px 0 5px;justify-content:space-between;gap:8px;flex-wrap:wrap"><span class="sd-admin-question-title">Preguntas y respuestas de este objetivo</span><button class="sd-ghost" type="button" onclick="simonDiceAddQuestion(this)">＋ Añadir pregunta</button></div><p class="sd-admin-help">Cada participante recibe una pregunta distinta. La respuesta correcta solo la conoce el sistema; no se muestra al usuario.</p><div data-sd-question-list>'+questions+'</div></div>';
  }
  window.simonDiceAddQuestion=function(btn){const stage=btn.closest('[data-sd-stage]'),list=stage?.querySelector('[data-sd-question-list]');if(list)list.insertAdjacentHTML('beforeend',questionHtml());};
  window.simonDiceRemoveQuestion=function(btn){btn.closest('[data-sd-question]')?.remove();};
  window.simonDiceAddStage=function(){const list=$('sd-stage-list');if(!list)return;list.insertAdjacentHTML('beforeend',stageHtml({},list.querySelectorAll('[data-sd-stage]').length));};
  window.simonDiceRemoveStage=function(btn){const card=btn.closest('[data-sd-stage]');if(card&&!confirm('¿Eliminar este checkpoint y sus preguntas?'))return;card?.remove();document.querySelectorAll('[data-sd-stage]').forEach((el,i)=>{const h=el.querySelector('.row b');if(h)h.textContent='Checkpoint '+(i+1);});};
  window.simonDiceMoveStage=function(btn,delta){const card=btn.closest('[data-sd-stage]'),list=$('sd-stage-list');if(!card||!list)return;const cards=Array.from(list.querySelectorAll('[data-sd-stage]')),i=cards.indexOf(card),target=cards[i+delta];if(!target)return;if(delta<0)list.insertBefore(card,target);else list.insertBefore(target,card);list.querySelectorAll('[data-sd-stage]').forEach((el,n)=>{const h=el.querySelector('.row b');if(h)h.textContent='Checkpoint '+(n+1);});};
  window.simonDiceSaveAdmin=async function(){
    if(Number(admin?.version||1)>1&&!confirm('Vas a publicar una nueva versión del reto. Por seguridad, el avance del reto anterior se reiniciará para todos los participantes. ¿Deseas continuar?')){const st=$('sd-admin-status');if(st)st.textContent='No se guardaron cambios. Puedes seguir editando los checkpoints.';return;}
    const c=context(),status=$('sd-admin-status'),button=$('sd-save-admin');if(button){button.disabled=true;button.textContent='Guardando…';}if(status)status.textContent='Validando configuración…';
    try{
      const etapas=Array.from(document.querySelectorAll('[data-sd-stage]')).map(card=>{
        const val=k=>card.querySelector('[data-field="'+k+'"]')?.value||'';
        const preguntas=Array.from(card.querySelectorAll('[data-sd-question]')).map(row=>({pregunta:row.querySelector('[data-q="pregunta"]')?.value.trim()||'',respuesta:row.querySelector('[data-q="respuesta"]')?.value.trim()||''})).filter(q=>q.pregunta||q.respuesta);
        return{titulo:val('titulo').trim(),objetivo:val('objetivo').trim(),pistas:val('pistas').split('\n').map(x=>x.trim()).filter(Boolean),preguntas};
      });
      const cfg={titulo:$('sd-title-admin')?.value.trim(),introduccion:$('sd-intro-admin')?.value.trim()||'',puntos:Number($('sd-points-admin')?.value),activo:!!$('sd-active-admin')?.checked,etapas};
      if(!cfg.titulo)throw new Error('Escribe el nombre del desafío.');
      if(!Number.isInteger(cfg.puntos)||cfg.puntos<0||cfg.puntos>100000)throw new Error('Define una recompensa válida entre 0 y 100000 puntos.');
      if(!etapas.length)throw new Error('Agrega al menos un objetivo / checkpoint.');
      for(let i=0;i<etapas.length;i++){
        const e=etapas[i];
        if(!e.titulo)throw new Error('Completa el nombre del objetivo '+(i+1)+'.');
        if(!e.objetivo)throw new Error('Describe qué debe lograr el usuario en el objetivo '+(i+1)+'.');
        if(!e.preguntas.length)throw new Error('Agrega al menos una pregunta al objetivo '+(i+1)+'.');
        if(e.preguntas.some(q=>!q.pregunta||!q.respuesta))throw new Error('Completa la pregunta y su respuesta correcta en el objetivo '+(i+1)+'.');
      }
      await rpc('simon_dice_admin_guardar',{p_admin:c.S.clave,p_config:cfg});
      await loadAdmin();const savedStatus=$('sd-admin-status');if(savedStatus)savedStatus.textContent='Configuración guardada. La nueva versión del desafío ya está lista.';
    }catch(e){if(status){status.textContent=e.message;status.classList.add('sd-error');}if(button){button.disabled=false;button.textContent='Reintentar guardado';}}
  };
  window.simonDiceRefresh=loadUser;
})();
