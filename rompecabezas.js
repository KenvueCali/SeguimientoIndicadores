/* Rompecabezas: niveles configurables, imágenes aleatorias y recompensas individuales. */
(function(){
  const $=id=>document.getElementById(id);
  const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const ctx=()=>window.getSalaJuegosContext?.();
  const rpc=(name,args)=>window.rpc(name,args);
  let userState=null,adminState=null,adminRequests=[],editLevelId=null,game=null,saveTimer=null,saveInFlight=Promise.resolve();
  function styles(){
    if($('rp-styles'))return;
    const s=document.createElement('style');s.id='rp-styles';
    s.textContent='.rp-levels{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:12px}.rp-level{border:1px solid var(--line);border-radius:14px;padding:12px;background:var(--card)}.rp-level img{width:100%;height:145px;object-fit:cover;border-radius:10px;background:var(--bg)}.rp-board{display:grid;gap:0;width:100%;max-width:900px;margin:0 auto;background:#fff;padding:0;border:1px solid #8aa0b4;touch-action:manipulation;isolation:isolate;overflow:hidden}.rp-slot{border:1px dashed #8aa0b4;background:rgba(255,255,255,.75);min-width:0;min-height:0;padding:0;cursor:pointer;position:relative;overflow:hidden;border-radius:0}.rp-slot.rp-filled{border:1px solid rgba(14,143,131,.65);background:#fff;cursor:grab;background-image:var(--rp-image);background-size:var(--rp-bg-size);background-position:var(--rp-bg-position);background-repeat:no-repeat}.rp-slot.rp-hint-target{position:relative;z-index:2;outline:4px solid #f2b632;outline-offset:-4px;box-shadow:inset 0 0 0 4px rgba(242,182,50,.55);animation:rpHintPulse 1s ease-in-out infinite alternate}.rp-hint-panel{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;margin:12px 0;padding:12px;border:1px solid #e5bd58;border-radius:12px;background:rgba(242,182,50,.10)}.rp-hint-button{background:#9a6900!important;color:#fff!important;border:0!important;font-weight:800}.rp-hint-button:disabled{opacity:.5;cursor:not-allowed}@keyframes rpHintPulse{from{filter:brightness(1)}to{filter:brightness(1.25);outline-color:#e49a00}}.rp-slot img{position:absolute;inset:0;width:100%;height:100%;object-fit:fill;pointer-events:none;display:block}.rp-tray{display:grid;grid-template-columns:repeat(auto-fill,minmax(66px,1fr));align-items:start;gap:8px;margin-top:12px}.rp-piece{padding:0;border:1px solid #a9b8c5;border-radius:3px;min-width:0;cursor:grab;background-color:#fff;background-image:var(--rp-image);background-size:var(--rp-bg-size);background-position:var(--rp-bg-position);background-repeat:no-repeat;position:relative;overflow:hidden;filter:drop-shadow(0 2px 3px rgba(0,0,0,.16))}.rp-piece.selected{outline:3px solid var(--gold);outline-offset:1px}.rp-admin-image{display:flex;align-items:center;gap:10px;padding:9px 0;border-top:1px solid var(--line)}.rp-admin-image img{width:76px;height:58px;object-fit:cover;border-radius:8px;background:var(--bg)}.rp-help{background:var(--bg);border-radius:10px;padding:10px 12px;font-size:.88rem}.rp-reference-wrap{position:relative;display:inline-block;max-width:100%;overflow:hidden;border-radius:12px;isolation:isolate}.rp-reference-wrap img{display:block;max-width:100%;max-height:360px;object-fit:contain;user-select:none;-webkit-user-drag:none;pointer-events:none}.rp-reference-watermark{position:absolute;inset:0;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));grid-template-rows:repeat(3,minmax(0,1fr));align-items:center;justify-items:center;pointer-events:none;overflow:hidden;background:repeating-linear-gradient(135deg,transparent 0 48px,rgba(255,255,255,.06) 49px 51px)}.rp-reference-watermark span{color:rgba(15,35,55,.62);font-size:clamp(10px,2vw,16px);font-weight:900;letter-spacing:1px;text-shadow:0 1px 2px rgba(255,255,255,.7);transform:rotate(-24deg);white-space:nowrap}.rp-board,.rp-tray,.rp-piece,.rp-slot{-webkit-user-select:none;user-select:none;-webkit-touch-callout:none}.rp-board img,.rp-tray img{-webkit-user-drag:none} @media print{#rp-root{display:none!important}}@media(max-width:560px){.rp-level img{height:110px}.rp-tray{grid-template-columns:repeat(auto-fill,minmax(56px,1fr));gap:6px}}';
    document.head.appendChild(s);
  }
  async function loadUser(){
    const c=ctx();if(!c?.S?.ced)return;
    styles();
    const root=$('rp-root');if(root)root.innerHTML='<p class="mute">Cargando niveles del rompecabezas…</p>';
    try{userState=await rpc('rompecabezas_usuario_estado',{p_ced:c.S.ced,p_clave:c.S.clave});renderLobby();}
    catch(e){if(root)root.innerHTML='<p class="err">No se pudo cargar el rompecabezas: '+esc(e.message)+'</p>';}
  }
  function renderLobby(){
    const root=$('rp-root');if(!root)return;
    const levels=userState?.levels||[];
    let html='<div class="row"><div><div class="mute">SALA DE JUEGOS · JUEGO 03</div><h2 style="margin:3px 0">🧩 Rompecabezas</h2><p class="mute" style="margin:0">Completa la imagen ubicando cada cuadro en su posición.</p></div><span class="tag">🏆 '+Number(userState?.points_total||0)+' puntos acumulados</span></div>';
    html+='<div class="rp-help" style="margin-top:12px"><div class="row"><b>🎯 Límite diario de recompensas</b><b>'+Number(userState?.points_today||0)+' / 100 puntos</b></div><div style="height:8px;background:var(--line);border-radius:99px;overflow:hidden;margin:8px 0"><div style="height:100%;width:'+Math.min(100,Number(userState?.points_today||0))+'%;background:var(--teal);border-radius:99px"></div></div><span class="mute">'+Number(userState?.daily_points_remaining??100)+' puntos disponibles hoy. Puedes seguir jugando aunque alcances el límite.</span></div>';html+='<div class="stats" style="margin-top:14px"><div><b>'+levels.length+'</b><span>Niveles disponibles</span></div><div><b>'+Number(userState?.completed_count||0)+'</b><span>Niveles completados</span></div><div><b>'+Number(userState?.points_total||0)+'</b><span>Puntos de Sala de Juegos</span></div><div><b>🎲</b><span>Imagen aleatoria</span></div></div>';
    if(!levels.length){html+='<div class="rp-help">Todavía no hay niveles publicados. Vuelve más tarde.</div>';}
    else{
      html+='<div class="rp-levels">';
      levels.forEach(l=>{
        const disabled=Number(l.images_count)<1;
        html+='<article class="rp-level"><div class="row"><b>'+esc(l.name)+'</b><span class="tag">'+(l.completed?'✓ Completado':l.active===false?'Inactivo':'Disponible')+'</span></div>';
        html+='<div style="margin:10px 0 7px;font-size:1.55rem">🧩 '+Number(l.pieces)+' fichas</div><div class="mute">'+Number(l.images_count)+' imagen(es) · Recompensa: <b>'+Number(l.points)+' puntos</b></div>';
        if(Number(l.pieces)>=625)html+='<div class="mute" style="margin-top:6px">💡 Dificultad experta · 2 pistas por partida</div>';else if(Number(l.pieces)>=361)html+='<div class="mute" style="margin-top:6px">💡 Dificultad avanzada · 4 pistas por partida</div>';
        html+='<button type="button" '+(disabled?'disabled':'')+' data-play-level="'+l.id+'" style="width:100%;margin-top:12px">'+(disabled?'Sin imágenes':l.has_progress?'↩ Continuar partida':l.completed?'↻ Repetir nivel':'▶ Comenzar')+'</button>';
        if(l.has_progress)html+='<p class="mute" style="margin:7px 0 0">Tienes una partida guardada. Continuarás desde la última ficha ubicada.</p>';
        if(l.completed)html+='<p class="mute" style="margin:7px 0 0">Ya recibiste la recompensa de este nivel. Puedes repetirlo, pero no volverá a sumar puntos.</p>';
        html+='</article>';
      });
      html+='</div>';
    }
    root.innerHTML=html;
    root.querySelectorAll('[data-play-level]').forEach(b=>b.addEventListener('click',()=>startLevel(b.dataset.playLevel)));
  }
  async function startLevel(id){
    const c=ctx(),root=$('rp-root');if(!c?.S?.ced||!root)return;
    root.innerHTML='<p class="mute">Preparando las fichas…</p>';
    try{
      const data=await rpc('rompecabezas_iniciar',{p_ced:c.S.ced,p_clave:c.S.clave,p_nivel_id:id});
      const image=new Image();
      image.onload=()=>{const n=Math.sqrt(Number(data.pieces));if(!Number.isInteger(n))throw new Error('La cantidad de fichas no es compatible.');const restored=Array.isArray(data.solution)?data.solution.map(v=>Number(v)<0?null:Number(v)):Array(Number(data.pieces)).fill(null);game={...data,image,side:n,slotToPiece:restored,trayOrder:shuffle(Array.from({length:Number(data.pieces)},(_,i)=>i).filter(i=>!restored.includes(i))),selectedPiece:null,completed:false,saveStatus:'guardado',hints_limit:Number(data.hints_limit||0),hints_remaining:Number(data.hints_remaining||0),hintHighlight:null};renderGame();};
      image.onerror=()=>{root.innerHTML='<p class="err">No se pudo cargar la imagen del rompecabezas.</p><button type="button" class="sec" onclick="rompecabezasLoadUser()">Volver</button>';};
      image.src=data.image_data;
    }catch(e){root.innerHTML='<p class="err">'+esc(e.message)+'</p><button type="button" class="sec" onclick="rompecabezasLoadUser()">Volver a niveles</button>';}
  }
  function shuffle(a){for(let i=a.length-1;i>0;i--){const j=Math.floor(Math.random()*(i+1));[a[i],a[j]]=[a[j],a[i]];}return a;}
  // Cada ficha es una ventana rectangular de la imagen original. Reutilizar
  // la misma imagen evita crear cientos de canvases y cadenas base64 en niveles grandes.
  function pieceStyle(id){
    const n=game.side,row=Math.floor(id/n),col=id%n;
    const w=game.image.naturalWidth/n,h=game.image.naturalHeight/n;
    const x=n>1?col*100/(n-1):0,y=n>1?row*100/(n-1):0;
    return 'aspect-ratio:'+w+'/'+h+';--rp-bg-size:'+n*100+'% '+n*100+'%;--rp-bg-position:'+x+'% '+y+'%;';
  }
  function pieceMarkup(){return '';}
  function renderGame(){
    const root=$('rp-root');if(!root||!game)return;
    const n=game.side;
    let html='<div class="row" style="align-items:flex-start"><div><div class="mute">NIVEL · '+esc(game.level_name)+'</div><h2 style="margin:3px 0">🧩 '+esc(game.image_name)+'</h2><p class="mute" style="margin:0">'+n+' × '+n+' · '+game.pieces+' fichas · '+game.points+' puntos al completar</p></div><button type="button" class="sec" onclick="rompecabezasBack()">Salir</button></div>';
    html+='<div class="rp-help" style="margin:12px 0">Cada ficha es un recorte rectangular de la imagen. Arrástrala al cuadro correspondiente o selecciónala y pulsa el cuadro donde debe ir. Puedes mover las fichas cuando lo necesites. <b>Tu avance se guarda automáticamente.</b></div>';
    if(game.hints_limit>0)html+='<div class="rp-hint-panel"><div><b>💡 Pistas disponibles: '+game.hints_remaining+' de '+game.hints_limit+'</b><div class="mute">Cada pista coloca una ficha correcta y resalta su posición.</div></div><button type="button" class="rp-hint-button" id="rp-use-hint" '+(game.hints_remaining<=0?'disabled':'')+'>✨ Usar pista</button></div>';
    html+='<div class="row" style="margin:8px 0"><b>Tablero</b><span class="tag">'+game.slotToPiece.filter((v,i)=>v===i).length+' / '+game.pieces+' correctas</span></div>';
    html+='<div id="rp-board" class="rp-board" style="grid-template-columns:repeat('+n+',minmax(0,1fr));grid-template-rows:repeat('+n+',minmax(0,1fr));aspect-ratio:'+game.image.naturalWidth+'/'+game.image.naturalHeight+'">';
    game.slotToPiece.forEach((piece,i)=>{
      if(piece===null)html+='<button type="button" class="rp-slot '+(game.hintHighlight===i?'rp-hint-target':'')+'" data-slot="'+i+'" aria-label="Cuadro vacío '+(i+1)+'"></button>';
      else html+='<button type="button" draggable="true" class="rp-slot rp-filled '+(game.hintHighlight===i?'rp-hint-target':'')+'" data-slot="'+i+'" data-slot-piece="'+piece+'" aria-label="Mover ficha '+(piece+1)+' desde casilla '+(i+1)+'" style="'+pieceStyle(piece)+'"></button>';
    });
    html+='</div><div class="row" style="margin-top:8px"><span id="rp-save-status" class="mute" aria-live="polite">'+(game.saveStatus==='guardando'?'Guardando avance…':'✓ Progreso guardado')+'</span><span class="mute">'+game.trayOrder.length+' por ubicar</span></div><div class="row" style="margin-top:16px"><b>Fichas mezcladas</b></div>';
    html+='<div id="rp-tray" class="rp-tray">';
    game.trayOrder.forEach(id=>html+='<button type="button" draggable="true" class="rp-piece '+(game.selectedPiece===id?'selected':'')+'" data-piece="'+id+'" aria-label="Ficha '+(id+1)+'" style="'+pieceStyle(id)+'"></button>');
    html+='</div>';
    html+='<div class="row" style="margin-top:14px"><span class="mute">La imagen de referencia está protegida con marca de agua. Úsala para consultar el modelo.</span><button type="button" class="sec" onclick="rompecabezasShowReference()">Ver imagen de referencia</button></div><div id="rp-reference" style="display:none;margin-top:10px;text-align:center"><div class="rp-reference-wrap"><img alt="Imagen de referencia KINGO" src="'+game.image.src+'" draggable="false"><div class="rp-reference-watermark" aria-hidden="true">'+Array.from({length:6},()=>'<span>KINGO · IMAGEN DE REFERENCIA</span>').join('')+'</div></div><p class="mute">Referencia de uso exclusivo durante esta partida.</p></div><p id="rp-feedback" class="mute" aria-live="polite"></p>';
    root.innerHTML=html;
    // Evita las acciones comunes de copia/descarga desde la interfaz del juego.
    root.addEventListener('contextmenu',e=>{if(game){e.preventDefault();const feedback=$('rp-feedback');if(feedback)feedback.textContent='La imagen de referencia está protegida; consulta la vista disponible dentro del juego.';}});
    root.addEventListener('dragstart',e=>{if(game){e.preventDefault();}});
    root.addEventListener('copy',e=>{if(game)e.preventDefault();});
    root.addEventListener('cut',e=>{if(game)e.preventDefault();});
    const hintButton=$('rp-use-hint');if(hintButton)hintButton.addEventListener('click',useHint);
    root.style.setProperty('--rp-image','url("'+game.image.src+'")');
    root.querySelectorAll('[data-piece]').forEach(b=>{
      b.addEventListener('click',()=>{game.selectedPiece=Number(b.dataset.piece);renderGame();});
      b.addEventListener('dragstart',e=>{game.selectedPiece=Number(b.dataset.piece);e.dataTransfer.setData('text/plain',b.dataset.piece);});
    });
    root.querySelectorAll('[data-slot]').forEach(b=>{
      b.addEventListener('click',()=>place(Number(b.dataset.slot)));
      b.addEventListener('dragover',e=>{e.preventDefault();e.dataTransfer.dropEffect='move';});
      b.addEventListener('drop',e=>{e.preventDefault();const id=Number(e.dataTransfer.getData('text/plain'));if(Number.isInteger(id)&&e.dataTransfer.getData('text/plain')!==''){game.selectedPiece=id;place(Number(b.dataset.slot));}});
      if(b.dataset.slotPiece!==undefined){
        b.addEventListener('dragstart',e=>{const id=Number(b.dataset.slotPiece);game.selectedPiece=id;e.dataTransfer.effectAllowed='move';e.dataTransfer.setData('text/plain',String(id));});
      }
    });
    const tray=$('rp-tray');
    if(tray){
      tray.addEventListener('dragover',e=>{e.preventDefault();e.dataTransfer.dropEffect='move';});
      tray.addEventListener('drop',e=>{
        e.preventDefault();
        const raw=e.dataTransfer.getData('text/plain');if(raw==='')return;
        const id=Number(raw);if(!Number.isInteger(id))return;
        const from=game.slotToPiece.indexOf(id);
        if(from>=0){game.slotToPiece[from]=null;if(!game.trayOrder.includes(id))game.trayOrder.push(id);}
        game.selectedPiece=null;renderGame();scheduleSave();
      });
    }
  }
  function place(slot){
    if(!game||game.completed)return;
    const current=game.slotToPiece[slot];
    if(game.selectedPiece===null){if(current!==null){game.slotToPiece[slot]=null;game.trayOrder.push(current);renderGame();scheduleSave();return;}renderGame();return;}
    const piece=game.selectedPiece;
    const previous=game.slotToPiece.indexOf(piece);
    if(previous===slot){game.selectedPiece=null;renderGame();return;}
    if(previous>=0)game.slotToPiece[previous]=null;
    if(current!==null)game.trayOrder.push(current);
    game.trayOrder=game.trayOrder.filter(x=>x!==piece);
    game.slotToPiece[slot]=piece;
    game.selectedPiece=null;game.hintHighlight=null;
    if(game.slotToPiece.every((v,i)=>v===i)){finishGame();return;}
    renderGame();scheduleSave();
  }
  // Aplica una pista actualizando los nodos existentes, sin reconstruir miles de elementos.
  function updateAfterHint(){
    if(!game)return;
    const root=$('rp-root'),board=$('rp-board'),tray=$('rp-tray');
    if(!root||!board||!tray)return;
    for(let i=0;i<game.slotToPiece.length;i++){
      const node=board.children[i],piece=game.slotToPiece[i];if(!node)continue;
      node.className='rp-slot'+(piece!==null?' rp-filled':'')+(game.hintHighlight===i?' rp-hint-target':'');
      node.removeAttribute('draggable');
      if(piece===null){
        delete node.dataset.slotPiece;node.setAttribute('aria-label','Cuadro vacío '+(i+1));
        node.style.backgroundImage='';node.style.backgroundSize='';node.style.backgroundPosition='';node.ondragstart=null;
      }else{
        node.dataset.slotPiece=String(piece);node.setAttribute('draggable','true');
        node.setAttribute('aria-label','Mover ficha '+(piece+1)+' desde casilla '+(i+1));
        node.style.cssText=pieceStyle(piece);
        node.ondragstart=e=>{const id=Number(node.dataset.slotPiece);game.selectedPiece=id;e.dataTransfer.effectAllowed='move';e.dataTransfer.setData('text/plain',String(id));};
      }
    }
    const existing=new Map(Array.from(tray.children).map(node=>[Number(node.dataset.piece),node]));
    const fragment=document.createDocumentFragment();
    game.trayOrder.forEach(id=>{
      let node=existing.get(id);
      if(!node){
        node=document.createElement('button');node.type='button';node.className='rp-piece';
        node.dataset.piece=String(id);node.setAttribute('aria-label','Ficha '+(id+1));
        node.addEventListener('click',()=>{game.selectedPiece=id;renderGame();});
        node.ondragstart=e=>{game.selectedPiece=id;e.dataTransfer.setData('text/plain',String(id));};
      }
      node.classList.toggle('selected',game.selectedPiece===id);
      node.style.cssText=pieceStyle(id);node.setAttribute('draggable','true');fragment.appendChild(node);
    });
    tray.replaceChildren(fragment);
    const tag=Array.from(root.querySelectorAll('.row .tag')).find(el=>el.textContent.includes('/'));
    if(tag)tag.textContent=game.slotToPiece.filter((v,i)=>v===i).length+' / '+game.pieces+' correctas';
    const panel=root.querySelector('.rp-hint-panel');
    if(panel){const label=panel.querySelector('b');if(label)label.textContent='💡 Pistas disponibles: '+game.hints_remaining+' de '+game.hints_limit;const button=panel.querySelector('button');if(button)button.disabled=game.hints_remaining<=0;}
  }
  async function useHint(){
    if(!game||game.completed||game.hints_remaining<=0)return;
    const button=$('rp-use-hint');if(button)button.disabled=true;
    const c=ctx();
    try{
      const result=await rpc('rompecabezas_usar_pista',{p_ced:c.S.ced,p_clave:c.S.clave,p_intento:game.attempt_id});
      game.slotToPiece=(result.solution||[]).map(v=>Number(v)<0?null:Number(v));
      game.trayOrder=shuffle(Array.from({length:Number(game.pieces)},(_,i)=>i).filter(i=>!game.slotToPiece.includes(i)));
      game.selectedPiece=null;game.hints_used=Number(result.hints_used||0);game.hints_remaining=Number(result.hints_remaining||0);game.hintHighlight=Number(result.target_slot);
      if(game.slotToPiece.every((v,i)=>v===i)){finishGame();return;}
      updateAfterHint();
      const feedback=$('rp-feedback');if(feedback)feedback.textContent='¡Pista aplicada! La ficha correcta quedó resaltada en el tablero.';
    }catch(e){if(button)button.disabled=false;const feedback=$('rp-feedback');if(feedback)feedback.textContent=e.message;else alert(e.message);}
  }
  async function finishGame(){
    if(!game||game.completed)return;await saveProgress();game.completed=true;
    const root=$('rp-root');if(root)root.innerHTML='<div class="card" style="text-align:center"><div style="font-size:3rem">🏆</div><h2>¡Rompecabezas completado!</h2><p class="mute">Validando tu resultado y los puntos…</p></div>';
    const c=ctx();
    try{
      const result=await rpc('rompecabezas_finalizar',{p_ced:c.S.ced,p_clave:c.S.clave,p_intento:game.attempt_id,p_solucion:game.slotToPiece});
      await loadUser();
      const earned=Number(result.points_earned||0),today=Number(userState?.points_today||0),remaining=Number(userState?.daily_points_remaining??100);
      const pending=Number(result.points_pending||0);const rewardMessage=result.already_completed?'Este nivel ya estaba completado; no se repitió la recompensa.':pending>0?'Se registró una solicitud para que el administrador revise '+pending+' puntos excedentes. Los puntos pendientes no se suman al ranking hasta su aprobación.':'Hoy llevas '+today+' de 100 puntos diarios. Te quedan '+remaining+' puntos disponibles.';
      if(root)root.innerHTML='<div class="card" style="text-align:center;padding:24px"><div style="font-size:3rem">🎉</div><h2>¡Excelente trabajo!</h2><p>Completaste <b>'+esc(game.level_name)+'</b>.</p><div style="font-size:2rem;font-weight:800;color:var(--teal)">+'+earned+' puntos acreditados</div>'+(pending>0?'<div class="tag pendiente" style="margin:8px 0">+'+pending+' puntos pendientes de aprobación</div>':'')+'<p class="mute">'+rewardMessage+'</p><button type="button" onclick="rompecabezasLoadUser()">Volver a niveles</button></div>';
      game=null;
    }catch(e){game.completed=false;if(root)root.innerHTML='<p class="err">'+esc(e.message)+'</p><button type="button" onclick="rompecabezasRetryFinish()">Volver a validar</button><button type="button" class="sec" onclick="rompecabezasBack()">Volver a niveles</button>';}
  }
  function scheduleSave(){if(!game||game.completed)return;game.saveStatus='pendiente';const el=$('rp-save-status');if(el)el.textContent='Cambios pendientes de guardar…';if(saveTimer)clearTimeout(saveTimer);saveTimer=setTimeout(()=>{saveTimer=null;saveProgress();},350);}
  function saveProgress(){if(!game||game.completed)return Promise.resolve();if(saveTimer){clearTimeout(saveTimer);saveTimer=null;}const c=ctx();if(!c?.S?.ced)return Promise.resolve();const snapshot=game.slotToPiece.map(v=>v===null?-1:v);game.saveStatus='guardando';const el=$('rp-save-status');if(el)el.textContent='Guardando avance…';saveInFlight=saveInFlight.catch(()=>{}).then(()=>rpc('rompecabezas_guardar_progreso',{p_ced:c.S.ced,p_clave:c.S.clave,p_intento:game.attempt_id,p_solucion:snapshot})).then(()=>{if(game&&game.attempt_id){game.saveStatus='guardado';const status=$('rp-save-status');if(status)status.textContent='✓ Progreso guardado';}}).catch(e=>{if(game){game.saveStatus='error';const status=$('rp-save-status');if(status)status.textContent='No se pudo guardar. Mantén esta pantalla abierta e inténtalo de nuevo.';}console.error('Rompecabezas: error de autoguardado',e);});return saveInFlight;}
  async function back(){await saveProgress();game=null;loadUser();}
  function retryFinish(){if(game)finishGame();}
  function showReference(){const el=$('rp-reference');if(el)el.style.display=el.style.display==='none'?'block':'none';}
  async function canvasToWebpDataURL(canvas,quality){
    const blob=await new Promise(resolve=>canvas.toBlob(resolve,'image/webp',quality));
    if(!blob)throw new Error('El navegador no pudo optimizar la imagen.');
    return await new Promise((resolve,reject)=>{
      const reader=new FileReader();reader.onload=()=>resolve(reader.result);
      reader.onerror=()=>reject(new Error('No se pudo preparar la imagen optimizada.'));
      reader.readAsDataURL(blob);
    });
  }
  async function preparePuzzleImage(file){
    if(!file||!file.type.startsWith('image/'))throw new Error('Selecciona una imagen válida.');
    if(file.size>12*1024*1024)throw new Error(file.name+' supera 12 MB.');
    let source=null,bitmap=null,objectUrl=null;
    try{
      if(typeof createImageBitmap==='function'){
        bitmap=await createImageBitmap(file);source=bitmap;
      }else{
        objectUrl=URL.createObjectURL(file);
        source=await new Promise((resolve,reject)=>{
          const img=new Image();img.onload=()=>resolve(img);
          img.onerror=()=>reject(new Error('La imagen '+file.name+' no es válida.'));
          img.src=objectUrl;
        });
      }
      const makeCanvas=async(max,quality)=>{
        const scale=Math.min(1,max/Math.max(source.width||source.naturalWidth,source.height||source.naturalHeight));
        const canvas=document.createElement('canvas');
        canvas.width=Math.max(1,Math.round((source.width||source.naturalWidth)*scale));
        canvas.height=Math.max(1,Math.round((source.height||source.naturalHeight)*scale));
        const c=canvas.getContext('2d',{alpha:false});
        if(!c)throw new Error('No se pudo preparar el lienzo de la imagen.');
        c.drawImage(source,0,0,canvas.width,canvas.height);
        const data=await canvasToWebpDataURL(canvas,quality);
        canvas.width=canvas.height=1;
        return data;
      };
      // Decodifica el archivo una sola vez y reutiliza esa imagen para original optimizado y miniatura.
      const [full,preview]=await Promise.all([makeCanvas(3000,.78),makeCanvas(360,.68)]);
      if(full.length>1500000)throw new Error(file.name+' sigue siendo muy pesada después de optimizarla. Prueba una imagen de menor peso.');
      return {full,preview};
    }catch(e){throw new Error(e?.message||('No se pudo optimizar '+file.name));}
    finally{if(bitmap)bitmap.close?.();if(objectUrl)URL.revokeObjectURL(objectUrl);}
  }
  function adminPanel(){
    const levels=adminState||[];
    let html='<section class="card" id="rp-admin-panel" style="border:1px solid #c6d9e7"><h2 style="margin-top:0">🧩 Administración · Rompecabezas</h2><p class="mute">Crea niveles de 4 a 900 fichas (hasta 30 × 30), define los puntos y carga imágenes. Al cambiar la cantidad de fichas se sugiere una recompensa inicial: 4–36: 5 pts · 49–100: 10 · 121–225: 20 · 256–400: 35 · 441–576: 50 · 625–900: 75. Puedes ajustar el valor antes de guardar. En niveles grandes, usa imágenes de alta resolución.</p>';
    html+='<details open style="margin:12px 0"><summary style="cursor:pointer;font-weight:800;padding:8px 0">1. Crear o editar niveles</summary><div style="padding:8px 0"><input id="rp-level-id" type="hidden" value="'+(editLevelId||'')+'"><div class="row" style="align-items:flex-end;flex-wrap:wrap"><div style="flex:1;min-width:180px"><label>Nombre del nivel</label><input id="rp-level-name" maxlength="70" placeholder="Ej. Nivel inicial"></div><div style="width:100px"><label>Orden</label><input id="rp-level-order" type="number" min="1" value="'+(levels.length+1)+'"></div><div style="width:140px"><label>Cantidad de fichas</label><select id="rp-level-pieces" onchange="rompecabezasAdminSuggestPoints()">'+Array.from({length:29},(_,i)=>(i+2)*(i+2)).map(n=>'<option value="'+n+'" '+(n===9?'selected':'')+'>'+n+' fichas ('+Math.sqrt(n)+' × '+Math.sqrt(n)+')'+(n<=36?' · Muy fácil':n<=100?' · Fácil':n<=225?' · Intermedio':n<=400?' · Difícil':n<=576?' · Avanzado':' · Experto')+'</option>').join('')+'</select></div><div style="width:120px"><label>Puntos</label><input id="rp-level-points" type="number" min="0" max="1000" value="5"></div><button type="button" onclick="rompecabezasAdminSaveLevel()">Guardar nivel</button><button type="button" class="sec" onclick="rompecabezasAdminResetLevel()">Limpiar</button></div></div></details>';
    html+='<details style="margin:12px 0"><summary style="cursor:pointer;font-weight:800;padding:8px 0">2. Cargar imágenes para un nivel</summary><div style="padding:8px 0"><label>Selecciona el nivel</label><select id="rp-image-level">'+levels.map(l=>'<option value="'+l.id+'">'+esc(l.name)+' · '+l.pieces+' fichas</option>').join('')+'</select><p class="mute">Para niveles básicos: 1600 × 1000 px o más. Para niveles de 400 a 900 fichas: recomendado 3000 × 2000 px o más. La imagen se optimiza automáticamente.</p><input id="rp-image-files" type="file" accept="image/png,image/jpeg,image/webp" multiple onchange="rompecabezasAdminUpload(this.files)"><p class="mute" id="rp-image-status">Puedes seleccionar varias imágenes a la vez.</p></div></details>';
    html+='<details style="margin:12px 0"><summary style="cursor:pointer;font-weight:800;padding:8px 0">3. Niveles e imágenes publicadas ('+levels.length+')</summary><div style="padding:8px 0">';
    if(!levels.length)html+='<p class="mute">Aún no hay niveles.</p>';
    levels.forEach(l=>{
      html+='<div style="padding:12px 0;border-top:1px solid var(--line)"><div class="row"><div><b>'+Number(l.order)+'. '+esc(l.name)+'</b><div class="mute">'+l.pieces+' fichas · '+(l.pieces<=36?'Muy fácil':l.pieces<=100?'Fácil':l.pieces<=225?'Intermedio':l.pieces<=400?'Difícil':l.pieces<=576?'Avanzado':'Experto')+' · '+l.points+' puntos · '+(l.active?'Publicado':'Oculto')+' · '+(l.images||[]).length+' imagen(es)</div></div><div class="row"><button type="button" class="sec" onclick="rompecabezasAdminEditLevel(\''+l.id+'\')">Editar</button><button type="button" class="sec" onclick="rompecabezasAdminToggleLevel(\''+l.id+'\','+(!l.active)+')">'+(l.active?'Ocultar':'Publicar')+'</button><button type="button" class="sec" onclick="rompecabezasAdminDeleteLevel(\''+l.id+'\')">Eliminar</button></div></div>';
      (l.images||[]).forEach(im=>{html+='<div class="rp-admin-image"><img src="'+im.preview+'" alt=""><div style="flex:1"><b>'+esc(im.name)+'</b><div class="mute">'+(im.active?'Activa':'Oculta')+'</div></div><button type="button" class="sec" onclick="rompecabezasAdminToggleImage(\''+im.id+'\','+(!im.active)+')">'+(im.active?'Ocultar':'Activar')+'</button><button type="button" class="sec" onclick="rompecabezasAdminDeleteImage(\''+im.id+'\')">Eliminar</button></div>';});
      html+='</div>';
    });
    html+='</div></details>';
    const pendingCount=adminRequests.filter(r=>r.estado==='pendiente').length;
    html+='<details style="margin:12px 0" '+(pendingCount?'open':'')+'><summary style="cursor:pointer;font-weight:800;padding:8px 0">4. Solicitudes de puntos excedentes ('+pendingCount+' pendientes)</summary><div style="padding:8px 0"><p class="mute">El sistema acredita automáticamente hasta 100 puntos diarios. El excedente queda pendiente y no entra al ranking hasta su aprobación.</p>';
    if(!adminRequests.length)html+='<p class="mute">Todavía no hay solicitudes.</p>';
    adminRequests.forEach(r=>{const pending=r.estado==='pendiente';html+='<div style="padding:12px 0;border-top:1px solid var(--line)"><div class="row"><div><b>'+esc(r.nombre)+' · '+esc(r.nivel)+'</b><div class="mute">'+esc(r.cedula)+' · '+Number(r.piezas)+' piezas · '+new Date(r.creada_en).toLocaleString('es-CO')+'</div></div><span class="tag '+(pending?'pendiente':r.estado==='aprobada'?'aceptada':'rechazada')+'">'+(pending?'Pendiente':r.estado==='aprobada'?'Aprobada':'Rechazada')+'</span></div><div class="row" style="margin:8px 0"><span>Prometidos: <b>'+Number(r.puntos_prometidos)+'</b></span><span>Acreditados: <b>'+Number(r.puntos_otorgados)+'</b></span><span>Pendientes: <b>'+Number(r.puntos_pendientes)+'</b></span></div>'+(pending?'<div class="row"><button type="button" data-rp-request="'+r.id+'" data-rp-approve="true">Aprobar excedente</button><button type="button" class="sec" data-rp-request="'+r.id+'" data-rp-approve="false">Rechazar</button></div>':(r.motivo_admin?'<div class="mute">Observación: '+esc(r.motivo_admin)+'</div>':'')+'<div class="mute">Resuelta por '+esc(r.resuelta_por||'administrador')+'</div>')+'</div>';});
    html+='</div></details></section>';
    return html;
  }
  async function loadAdmin(){
    const c=ctx();if(!c?.S?.a)return;
    adminState=await rpc('rompecabezas_admin_estado',{p_admin:c.S.clave});
    try{adminRequests=await rpc('rompecabezas_admin_solicitudes_estado',{p_admin:c.S.clave})||[];}catch(e){adminRequests=[];console.warn('No se pudieron cargar solicitudes de puntos de rompecabezas',e);}
    const host=$('sj-admin-content');if(!host)return;
    const old=$('rp-admin-panel');if(old)old.outerHTML=adminPanel();else host.insertAdjacentHTML('beforeend',adminPanel());
    host.querySelectorAll('[data-rp-request]').forEach(b=>b.addEventListener('click',()=>resolveRequest(b.dataset.rpRequest,b.dataset.rpApprove==='true')));
    if(editLevelId){const l=adminState.find(x=>x.id===editLevelId);if(l){$('rp-level-id').value=l.id;$('rp-level-name').value=l.name;$('rp-level-order').value=l.order;$('rp-level-pieces').value=l.pieces;$('rp-level-points').value=l.points;}}
  }
  function suggestPoints(){const pieces=Number($('rp-level-pieces')?.value)||4;const points=pieces<=36?5:pieces<=100?10:pieces<=225?20:pieces<=400?35:pieces<=576?50:75;const field=$('rp-level-points');if(field&&!editLevelId)field.value=String(points);}
  async function resolveRequest(id,approve){const c=ctx();if(!c?.S?.a||!c.S.clave)return;const reason=prompt(approve?'Observación opcional para aprobar el excedente:':'Motivo del rechazo:','');if(reason===null)return;if(!approve&&!reason.trim()){alert('Indica el motivo del rechazo para dejar trazabilidad.');return;}try{await rpc('rompecabezas_admin_solicitud_resolver',{p_admin:c.S.clave,p_solicitud:id,p_aprobar:approve,p_motivo:reason.trim()||null});await loadAdmin();alert(approve?'Excedente aprobado y acreditado.':'Solicitud rechazada.');}catch(e){alert(e.message);}}
  async function saveLevel(){
    const c=ctx(),id=$('rp-level-id')?.value||null,name=$('rp-level-name')?.value.trim(),order=Number($('rp-level-order')?.value),pieces=Number($('rp-level-pieces')?.value),points=Number($('rp-level-points')?.value);
    if(!name||name.length<2||!Number.isInteger(order)||order<1||!Number.isInteger(pieces)||pieces<4||pieces>900||!Number.isInteger(Math.sqrt(pieces))||!Number.isInteger(points)||points<0||points>1000){alert('Revisa el nombre, orden, cantidad de fichas (cuadrado entre 4 y 900) y puntos del nivel.');return;}
    try{await rpc('rompecabezas_admin_nivel_guardar',{p_admin:c.S.clave,p_id:id,p_nombre:name,p_orden:order,p_piezas:pieces,p_puntos:points,p_activa:true});editLevelId=null;await loadAdmin();alert('Nivel guardado.');}
    catch(e){alert(e.message);}
  }
  function editLevel(id){
    const l=(adminState||[]).find(x=>x.id===id);if(!l)return;editLevelId=id;
    $('rp-level-id').value=l.id;$('rp-level-name').value=l.name;$('rp-level-order').value=l.order;$('rp-level-pieces').value=l.pieces;$('rp-level-points').value=l.points;
    const d=$('rp-admin-panel')?.querySelector('details');if(d)d.open=true;
    $('rp-level-name')?.focus();
  }
  function resetLevel(){editLevelId=null;const id=$('rp-level-id');if(id)id.value='';const n=$('rp-level-name');if(n)n.value='';const o=$('rp-level-order');if(o)o.value=String((adminState||[]).length+1);const p=$('rp-level-points');if(p)p.value='5';}
  async function toggleLevel(id,active){const l=(adminState||[]).find(x=>x.id===id);if(!l)return;const c=ctx();try{await rpc('rompecabezas_admin_nivel_guardar',{p_admin:c.S.clave,p_id:id,p_nombre:l.name,p_orden:l.order,p_piezas:l.pieces,p_puntos:l.points,p_activa:active});await loadAdmin();}catch(e){alert(e.message);}}
  async function deleteLevel(id){if(!confirm('¿Eliminar este nivel? Solo se permite si ningún usuario lo ha completado.'))return;const c=ctx();try{await rpc('rompecabezas_admin_nivel_eliminar',{p_admin:c.S.clave,p_id:id});await loadAdmin();}catch(e){alert(e.message);}}
  async function uploadImages(files){
    const c=ctx(),level=$('rp-image-level')?.value,list=Array.from(files||[]);
    if(!level||!list.length){alert('Selecciona un nivel y al menos una imagen.');return;}
    const status=$('rp-image-status');let next=0,done=0,failed=[];
    if(status)status.textContent='Optimizando y cargando '+list.length+' imagen(es)…';
    const worker=async()=>{
      while(next<list.length){
        const i=next++,file=list[i];
        try{
          if(status)status.textContent='Procesando '+(i+1)+' de '+list.length+': '+file.name;
          const {full,preview}=await preparePuzzleImage(file);
          const name=file.name.split('.').slice(0,-1).join('.')||file.name;
          await rpc('rompecabezas_admin_imagen_guardar',{p_admin:c.S.clave,p_id:null,p_nivel_id:level,p_nombre:name,p_imagen:full,p_preview:preview,p_activa:true});
          done++;
          if(status)status.textContent='Cargadas '+done+' de '+list.length+' · '+file.name;
        }catch(e){
          failed.push(file.name+': '+(e?.message||'Error desconocido'));
          if(status)status.textContent='Cargadas '+done+' de '+list.length+' · Error en '+file.name;
        }
      }
    };
    // Dos cargas simultáneas: acelera lotes sin saturar el navegador ni Supabase.
    await Promise.all(Array.from({length:Math.min(2,list.length)},()=>worker()));
    await loadAdmin();
    const input=$('rp-image-files');if(input)input.value='';
    if(status)status.textContent='Proceso terminado: '+done+' de '+list.length+' imagen(es) cargadas.'+(failed.length?' '+failed.length+' con error. '+failed.join(' | '):'');
  }
  async function toggleImage(id,active){const c=ctx();try{await rpc('rompecabezas_admin_imagen_estado',{p_admin:c.S.clave,p_id:id,p_activa:active});await loadAdmin();}catch(e){alert(e.message);}}
  async function deleteImage(id){if(!confirm('¿Eliminar esta imagen?'))return;const c=ctx();try{await rpc('rompecabezas_admin_imagen_eliminar',{p_admin:c.S.clave,p_id:id});await loadAdmin();}catch(e){alert(e.message);}}
  document.addEventListener('keydown',e=>{if(!game)return;const key=String(e.key||'').toLowerCase();const mod=e.ctrlKey||e.metaKey;if((mod&&['c','x','s','p','u'].includes(key))||key==='printscreen'||(e.shiftKey&&key==='insert')){e.preventDefault();e.stopPropagation();const feedback=$('rp-feedback');if(feedback)feedback.textContent='Las opciones de copiar, guardar e imprimir están deshabilitadas durante el rompecabezas. Usa la imagen de referencia dentro del juego.';}},true);
  document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='hidden')saveProgress();});
  window.addEventListener('pagehide',()=>{saveProgress();});
  const adminBodyObserver=new MutationObserver(()=>{
    const host=$('sj-admin-content');
    if(host&&!$('rp-admin-panel')&&adminState&&!window.__rpAdminReloading){
      window.__rpAdminReloading=true;
      loadAdmin().catch(()=>{}).finally(()=>{window.__rpAdminReloading=false;});
    }
  });
  adminBodyObserver.observe(document.body,{childList:true,subtree:true});
  const oldAdminInit=window.salaJuegosAdminInit;
  if(oldAdminInit)window.salaJuegosAdminInit=async function(){await oldAdminInit();try{await loadAdmin();}catch(e){const h=$('sj-admin-content');if(h)h.insertAdjacentHTML('beforeend','<div class="card err">No se pudo cargar Rompecabezas: '+esc(e.message)+'</div>');}};
  Object.assign(window,{
    rompecabezasLoadUser:loadUser,rompecabezasBack:back,rompecabezasRetryFinish:retryFinish,rompecabezasShowReference:showReference,rompecabezasUseHint:useHint,
    rompecabezasAdminSaveLevel:saveLevel,rompecabezasAdminEditLevel:editLevel,rompecabezasAdminResetLevel:resetLevel,
    rompecabezasAdminToggleLevel:toggleLevel,rompecabezasAdminDeleteLevel:deleteLevel,rompecabezasAdminUpload:uploadImages,
    rompecabezasAdminToggleImage:toggleImage,rompecabezasAdminDeleteImage:deleteImage,
    rompecabezasAdminSuggestPoints:suggestPoints,rompecabezasAdminResolveRequest:resolveRequest
  });
})();