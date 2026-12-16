/* Extensión Flappy Bird Kenvue: mapa secuencial y administración de mundos. */
(function(){
  let rawRpc=null, selectedId=null, adminWorlds=[], editingWorld=null, coverData='', backgroundData='', pendingLevelPipes={};
  const $=id=>document.getElementById(id);
  const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  async function rpcWrapped(fn,body){
    if(fn==='sala_juegos_iniciar_partida'){
      if(!selectedId)throw new Error('Selecciona primero un nivel desbloqueado.');
      return rawRpc('sala_juegos_iniciar_nivel',{...body,p_nivel_id:selectedId});
    }
    const result=await rawRpc(fn,body);
    if(fn==='sala_juegos_usuario'){
      window.__sjKenvueWorlds=await rawRpc('sala_juegos_mundos_usuario',body)||[];
      renderMap();
    }
    if(fn==='sala_juegos_admin_estado'){
      adminWorlds=await rawRpc('sala_juegos_mundos_admin_estado',body)||[];
      window.__sjKenvueAdminWorlds=adminWorlds;
      result.worlds=adminWorlds;
    }
    if(fn==='sala_juegos_finalizar_partida'&&selectedId){
      const l=(window.__sjKenvueWorlds||[]).flatMap(w=>w.levels||[]).find(x=>x.id===selectedId);
      result.level_completed=!result.replay&&!!(l&&Number(body.p_puntaje)>=Number(l.target));
    }
    return result;
  }
  Object.defineProperty(window,'rpc',{configurable:true,enumerable:true,get(){return rpcWrapped;},set(fn){rawRpc=fn;}});
  function getLevels(){return (window.__sjKenvueWorlds||[]).flatMap(w=>w.levels||[]);}
  function renderMap(){
    const host=$('sj-world-map');if(!host)return;
    const worlds=window.__sjKenvueWorlds||[],levels=getLevels();
    if(!worlds.length){host.innerHTML='<b>🌎 Tu recorrido Kenvue</b><p class="mute">No hay mundos activos disponibles.</p>';return;}
    const current=levels.find(l=>l.id===selectedId);if(!selectedId||!current||!current.unlocked){
      const next=levels.find(l=>l.unlocked&&!l.completed)||levels.find(l=>l.unlocked);selectedId=next?next.id:null;
    }
    window.__sjKenvueSelectedLevelId=selectedId;
    let html='<div class="row"><div><b>🌎 Tu recorrido Kenvue</b><div class="mute">Completa todos los niveles de cada marca para desbloquear el siguiente mundo.</div></div><span class="tag">'+levels.filter(l=>l.completed).length+'/'+levels.length+' niveles</span></div>';
    worlds.forEach((w,i)=>{
      html+='<section style="margin-top:14px;padding:14px;border:1px solid var(--line);border-radius:14px;opacity:'+(w.unlocked?'1':'.62')+'">';
      html+='<div class="row">'+(w.cover?'<img src="'+w.cover+'" alt="" style="width:58px;height:58px;object-fit:cover;border-radius:10px">':'<span style="font-size:2rem">🌍</span>')+'<div style="flex:1"><b>Mundo '+(i+1)+' · '+esc(w.name)+'</b><div class="mute">'+esc(w.brand)+' · '+esc(w.description||'')+'</div></div><span class="tag">'+(w.completed?'🏆 Completado':w.unlocked?'🔓 Disponible':'🔒 Bloqueado')+'</span></div>';
      html+='<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(145px,1fr));gap:8px;margin-top:12px">';
      (w.levels||[]).forEach(l=>{html+='<button type="button" class="'+(selectedId===l.id?'':'sec')+'" '+(!l.unlocked?'disabled':'')+' onclick="salaJuegosKenvueSelect(\''+l.id+'\')" style="text-align:left;white-space:normal;min-height:60px"><b>'+(l.completed?'↻ Repetir · ':l.unlocked?'▶ ':'🔒 ')+esc(l.name)+'</b><small style="display:block;margin-top:3px">Récord objetivo: '+l.target+' · '+esc(l.difficulty)+'</small></button>';});
      html+='</div></section>';
    });
    const chosen=getLevels().find(l=>l.id===selectedId);window.__sjKenvueSelectedLevelData=chosen||null;setSelectedLevelPipes(chosen||null);
    html+='<p class="mute">Nivel seleccionado: <b>'+esc(chosen?.name||'Ninguno')+'</b>. '+(chosen?.completed?'Este nivel ya está completado. Puedes repetirlo para mejorar tu récord; las repeticiones no entregan puntos.':'Consigue el récord objetivo en una partida para completarlo.')+'</p>';
    host.innerHTML=html;
    const btn=$('sj-start');if(btn&&!window.salaJuegosIsActive?.()){btn.disabled=!chosen;btn.textContent=chosen?'▶ Jugar · '+chosen.name:'Sin niveles disponibles';}
    const world=worlds.find(w=>(w.levels||[]).some(l=>l.id===selectedId));
    window.__sjKenvueBackground=null;
    if(world?.background){const img=new Image();img.onload=()=>{window.__sjKenvueBackground=img;};img.src=world.background;}
  }
  function setSelectedLevelPipes(level){
    const cfg=level?.pipes||{};
    const images={top:null,bottom:null};
    ['top','bottom'].forEach(side=>{
      const src=cfg[side];if(!src)return;
      const img=new Image();img.onload=()=>{images[side]=img;if(window.salaJuegosIsActive?.())window.dispatchEvent(new Event('resize'));};img.src=src;
    });
    window.__sjKenvuePipeImages=images;
  }
  async function previewLevelPipe(file,levelId,side){
    if(!file)return;
    try{
      const data=await readImage(file);
      if(data.length>480000)throw new Error('La imagen optimizada es demasiado grande. Usa una imagen más sencilla.');
      pendingLevelPipes[levelId]=pendingLevelPipes[levelId]||{};
      pendingLevelPipes[levelId][side]=data;
      const img=$('sjk-pipe-'+side+'-'+levelId);if(img){img.src=data;img.style.display='block';}
      const status=$('sjk-pipe-status-'+levelId);if(status)status.textContent='Imagen preparada. Guarda para publicarla en este nivel.';
    }catch(e){alert(e.message||'No se pudo procesar la imagen.');}
  }
  async function saveLevelPipes(levelId){
    const level=adminWorlds.flatMap(w=>w.levels||[]).find(l=>l.id===levelId);
    if(!level)return;
    const pending=pendingLevelPipes[levelId]||{},current=level.pipes||{};
    const top=pending.top||current.top||null,bottom=pending.bottom||current.bottom||null;
    if(!top&&!bottom){alert('Selecciona al menos una imagen de tubo.');return;}
    const status=$('sjk-pipe-status-'+levelId);if(status)status.textContent='Guardando imágenes…';
    try{
      await window.rpc('sala_juegos_admin_guardar_tubos_nivel',{
        p_admin:window.getSalaJuegosContext().S.clave,p_nivel_id:levelId,
        p_imagen_superior:top,p_imagen_inferior:bottom
      });
      delete pendingLevelPipes[levelId];await refreshAdmin();
      const msg=$('sjk-pipe-status-'+levelId);if(msg)msg.textContent='Tubos guardados para este nivel.';
    }catch(e){if(status)status.textContent='No se pudieron guardar las imágenes.';alert(e.message);}
  }
  async function resetLevelPipes(levelId){
    if(!confirm('¿Restablecer los tubos predeterminados para este nivel?'))return;
    try{
      await window.rpc('sala_juegos_admin_guardar_tubos_nivel',{
        p_admin:window.getSalaJuegosContext().S.clave,p_nivel_id:levelId,
        p_imagen_superior:null,p_imagen_inferior:null
      });
      delete pendingLevelPipes[levelId];await refreshAdmin();
    }catch(e){alert(e.message);}
  }
  function selectLevel(id){
    const l=getLevels().find(x=>x.id===id);if(!l||!l.unlocked)return;
    selectedId=id;window.__sjKenvueSelectedLevelId=id;renderMap();
    const msg=$('sj-message');if(msg)msg.textContent=l.completed?'Nivel seleccionado: '+l.name+'. Puedes repetirlo para practicar; las repeticiones no suman puntos ni desbloquean niveles.':'Nivel seleccionado: '+l.name+'. Consigue '+l.target+' puntos en una partida para completarlo.';
  }
  window.salaJuegosKenvueSelect=selectLevel;
  const originalUserHtml=window.salaJuegosHtml;
  if(originalUserHtml)window.salaJuegosHtml=function(){return originalUserHtml().replace('<div class="stats">','<div class="card" id="sj-world-map"><b>🌎 Tu recorrido Kenvue</b><p class="mute">Cargando mundos…</p></div><div class="stats">');};
  const originalAdminHtml=window.salaJuegosAdminHtml;
  if(originalAdminHtml)window.salaJuegosAdminHtml=function(){return originalAdminHtml().replace('<section id="sj-admin-flappy">','<section id="sj-admin-flappy"><div id="sj-world-admin-placeholder"></div>');};
  function readImage(file){return new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>{const img=new Image();img.onload=()=>{const scale=Math.min(1,900/Math.max(img.width,img.height));const canvas=document.createElement('canvas');canvas.width=Math.round(img.width*scale);canvas.height=Math.round(img.height*scale);canvas.getContext('2d').drawImage(img,0,0,canvas.width,canvas.height);resolve(canvas.toDataURL('image/webp',.78));};img.onerror=reject;img.src=reader.result;};reader.onerror=reject;reader.readAsDataURL(file);});}
  async function preview(file,kind){if(!file)return;try{const data=await readImage(file);if(kind==='cover')coverData=data;else backgroundData=data;const img=$(kind==='cover'?'sjk-cover-preview':'sjk-bg-preview');if(img){img.src=data;img.style.display='block';}}catch(e){alert('No se pudo procesar la imagen.');}}
  function adminHtml(){
    const worlds=adminWorlds;
    let cards=worlds.map(w=>{
      const levels=(w.levels||[]).map(l=>'<div style="border-top:1px dashed var(--line);padding:9px 0"><div class="row"><span><b>'+l.order+'. '+esc(l.name)+'</b> · Récord '+l.target+' · '+esc(l.difficulty)+' · Completaron: '+(l.completed_users||0)+' · '+(l.active?'Activo':'Inactivo')+'</span><span class="row"><button class="sec" onclick="salaJuegosKenvueEditLevel(\''+w.id+'\',\''+l.id+'\')">Editar</button><button class="sec" onclick="salaJuegosKenvueToggleLevel(\''+w.id+'\',\''+l.id+'\','+(!l.active)+')">'+(l.active?'Desactivar':'Activar')+'</button></span></div><details style="margin-top:7px"><summary style="cursor:pointer;font-weight:600">🧱 Editar tubos de este nivel</summary><p class="mute" style="margin:8px 0">Formato recomendado: <b>300 × 800 px</b>, PNG o WebP transparente. Deja el cuerpo centrado ocupando aproximadamente el 82% del ancho y la boca superior/inferior a todo el ancho. Sin márgenes transparentes grandes. Tubo superior: boca abajo; tubo inferior: boca arriba. El juego conserva el tamaño de la boca y adapta el cuerpo a la altura disponible.</p><div class="row" style="align-items:flex-start;gap:12px;flex-wrap:wrap;margin-top:8px"><div style="flex:1;min-width:180px"><label>Tubo superior</label><input type="file" accept="image/png,image/jpeg,image/webp" onchange="salaJuegosKenvuePipePreview(this.files[0],\''+l.id+'\',\'top\')"><img id="sjk-pipe-top-'+l.id+'" alt="Vista previa tubo superior" src="'+(l.pipes?.top||'')+'" style="display:'+(l.pipes?.top?'block':'none')+';max-height:90px;max-width:100%;object-fit:contain;margin-top:5px"></div><div style="flex:1;min-width:180px"><label>Tubo inferior</label><input type="file" accept="image/png,image/jpeg,image/webp" onchange="salaJuegosKenvuePipePreview(this.files[0],\''+l.id+'\',\'bottom\')"><img id="sjk-pipe-bottom-'+l.id+'" alt="Vista previa tubo inferior" src="'+(l.pipes?.bottom||'')+'" style="display:'+(l.pipes?.bottom?'block':'none')+';max-height:90px;max-width:100%;object-fit:contain;margin-top:5px"></div><div style="display:flex;gap:6px;align-items:flex-end"><button type="button" onclick="salaJuegosKenvueSavePipes(\''+l.id+'\')">Guardar tubos</button><button type="button" class="sec" onclick="salaJuegosKenvueResetPipes(\''+l.id+'\')">Restablecer</button></div></div><small class="mute" id="sjk-pipe-status-'+l.id+'">Si no configuras imágenes, se usarán los tubos predeterminados.</small></details></div>').join('');
      return '<section style="border-top:1px solid var(--line);margin-top:14px;padding-top:12px"><div class="row"><b>'+esc(w.name)+' · '+esc(w.brand)+'</b><span class="tag">'+(w.active?'Publicado':'Inactivo')+' · Orden '+w.order+' · Desbloqueado: '+(w.unlocked_users||0)+' · Completado: '+(w.completed_users||0)+'</span></div><div class="row"><button class="sec" onclick="salaJuegosKenvueEditWorld(\''+w.id+'\')">Editar mundo</button><button class="sec" onclick="salaJuegosKenvueToggleWorld(\''+w.id+'\','+(!w.active)+')">'+(w.active?'Desactivar':'Activar')+'</button></div>'+levels+'</section>';
    }).join('');
    return '<div class="card" id="sj-world-admin"><h2>🌎 Mundos Kenvue y niveles</h2><p class="mute">Cada mundo representa una marca. El siguiente se desbloquea cuando se completan todos los niveles activos del anterior. Los avances se conservan al editar o desactivar contenido.</p><input id="sjk-world-id" type="hidden"><div class="row"><div style="flex:1"><label>Nombre del mundo</label><input id="sjk-world-name" maxlength="60" placeholder="Ej. Mundo del cuidado"></div><div style="flex:1"><label>Marca</label><input id="sjk-world-brand" maxlength="60" placeholder="Marca Kenvue"></div><div style="width:85px"><label>Orden</label><input id="sjk-world-order" type="number" min="1" value="'+(worlds.length+1)+'"></div></div><label>Descripción</label><input id="sjk-world-description" maxlength="240"><div class="row"><div style="flex:1"><label>Portada</label><input type="file" accept="image/png,image/jpeg,image/webp" onchange="salaJuegosKenvuePreview(this.files[0],\'cover\')"></div><div style="flex:1"><label>Fondo del juego</label><input type="file" accept="image/png,image/jpeg,image/webp" onchange="salaJuegosKenvuePreview(this.files[0],\'background\')"></div><button onclick="salaJuegosKenvueSaveWorld()">Guardar mundo</button></div><div class="row"><img id="sjk-cover-preview" style="display:none;width:65px;height:65px;object-fit:cover"><img id="sjk-bg-preview" style="display:none;width:120px;height:65px;object-fit:cover"></div><hr><input id="sjk-level-id" type="hidden"><h3>Configurar nivel</h3><div class="row"><div style="flex:1"><label>Mundo</label><select id="sjk-level-world">'+worlds.map(w=>'<option value="'+w.id+'">'+esc(w.name)+' · '+esc(w.brand)+'</option>').join('')+'</select></div><div style="flex:1"><label>Nombre del nivel</label><input id="sjk-level-name" maxlength="60"></div><div style="width:75px"><label>Orden</label><input id="sjk-level-order" type="number" min="1" value="1"></div><div style="width:100px"><label>Récord objetivo</label><input id="sjk-level-target" type="number" min="1" max="500" value="10"></div></div><div class="row"><div><label>Dificultad</label><select id="sjk-level-difficulty"><option value="facil">Fácil</option><option value="media" selected>Media</option><option value="dificil">Difícil</option></select></div><div><label>Velocidad</label><input id="sjk-level-speed" type="number" min=".7" max="2.5" step=".1" value="1"></div><div><label>Espacio obstáculos</label><input id="sjk-level-gap" type="number" min="90" max="220" value="154"></div><button onclick="salaJuegosKenvueSaveLevel()">Guardar nivel</button></div>'+cards+'</div>';
  }
  async function refreshAdmin(){await window.salaJuegosAdminInit?.();}
  async function saveWorld(){
    const id=$('sjk-world-id').value||null,name=$('sjk-world-name').value.trim(),brand=$('sjk-world-brand').value.trim(),order=Number($('sjk-world-order').value),description=$('sjk-world-description').value||'';
    if(!name||!brand||!Number.isInteger(order)||order<1){alert('Completa nombre, marca y orden.');return;}
    try{await window.rpc('sala_juegos_admin_mundo_guardar',{p_admin:window.getSalaJuegosContext().S.clave,p_id:id,p_nombre:name,p_marca:brand,p_descripcion:description,p_orden:order,p_portada:coverData,p_fondo:backgroundData,p_activa:true});editingWorld=null;coverData='';backgroundData='';$('sjk-world-id').value='';$('sjk-world-name').value='';$('sjk-world-brand').value='';$('sjk-world-description').value='';$('sjk-world-order').value=String(adminWorlds.length+1);await refreshAdmin();}catch(e){alert(e.message);}
  }
  function editWorld(id){const w=adminWorlds.find(x=>x.id===id);if(!w)return;editingWorld=w;$('sjk-world-id').value=w.id;$('sjk-world-name').value=w.name;$('sjk-world-brand').value=w.brand;$('sjk-world-description').value=w.description||'';$('sjk-world-order').value=w.order;coverData=w.cover||'';backgroundData=w.background||'';[['sjk-cover-preview',coverData],['sjk-bg-preview',backgroundData]].forEach(([id,src])=>{const im=$(id);if(im){im.src=src;im.style.display=src?'block':'none';}});}
  async function toggleWorld(id,active){const w=adminWorlds.find(x=>x.id===id);if(!w)return;try{await window.rpc('sala_juegos_admin_mundo_guardar',{p_admin:window.getSalaJuegosContext().S.clave,p_id:id,p_nombre:w.name,p_marca:w.brand,p_descripcion:w.description,p_orden:w.order,p_portada:w.cover||'',p_fondo:w.background||'',p_activa:active});await refreshAdmin();}catch(e){alert(e.message);}}
  function editLevel(worldId,id){const w=adminWorlds.find(x=>x.id===worldId),l=(w?.levels||[]).find(x=>x.id===id);if(!l)return;$('sjk-level-id').value=l.id;$('sjk-level-world').value=worldId;$('sjk-level-name').value=l.name;$('sjk-level-order').value=l.order;$('sjk-level-target').value=l.target;$('sjk-level-difficulty').value=l.difficulty;$('sjk-level-speed').value=l.speed;$('sjk-level-gap').value=l.gap;}
  async function saveLevel(){const id=$('sjk-level-id').value||null,world=$('sjk-level-world').value,name=$('sjk-level-name').value.trim(),order=Number($('sjk-level-order').value),target=Number($('sjk-level-target').value),difficulty=$('sjk-level-difficulty').value,speed=Number($('sjk-level-speed').value),gap=Number($('sjk-level-gap').value);if(!world||!name||!Number.isInteger(order)||!Number.isInteger(target)){alert('Completa los datos del nivel.');return;}try{await window.rpc('sala_juegos_admin_nivel_mundo_guardar',{p_admin:window.getSalaJuegosContext().S.clave,p_id:id,p_mundo_id:world,p_nombre:name,p_orden:order,p_objetivo:target,p_dificultad:difficulty,p_velocidad:speed,p_espacio:gap,p_activa:true});await refreshAdmin();}catch(e){alert(e.message);}}
  async function toggleLevel(worldId,id,active){const w=adminWorlds.find(x=>x.id===worldId),l=(w?.levels||[]).find(x=>x.id===id);if(!l)return;try{await window.rpc('sala_juegos_admin_nivel_mundo_guardar',{p_admin:window.getSalaJuegosContext().S.clave,p_id:id,p_mundo_id:worldId,p_nombre:l.name,p_orden:l.order,p_objetivo:l.target,p_dificultad:l.difficulty,p_velocidad:l.speed,p_espacio:l.gap,p_activa:active});await refreshAdmin();}catch(e){alert(e.message);}}
  window.salaJuegosKenvuePreview=preview;window.salaJuegosKenvuePipePreview=previewLevelPipe;window.salaJuegosKenvueSavePipes=saveLevelPipes;window.salaJuegosKenvueResetPipes=resetLevelPipes;window.salaJuegosKenvueSaveWorld=saveWorld;window.salaJuegosKenvueEditWorld=editWorld;window.salaJuegosKenvueToggleWorld=toggleWorld;window.salaJuegosKenvueSaveLevel=saveLevel;window.salaJuegosKenvueEditLevel=editLevel;window.salaJuegosKenvueToggleLevel=toggleLevel;
  function mountWorldAdmin(){
    const flappy=$('sj-admin-flappy');
    if(!flappy)return;
    const panel=$('sj-world-admin');
    if(panel){if(!flappy.contains(panel))flappy.appendChild(panel);return;}
    const placeholder=$('sj-world-admin-placeholder');
    if(placeholder){placeholder.outerHTML=adminHtml();return;}
    flappy.insertAdjacentHTML('beforeend',adminHtml());
  }
  function observeAdmin(){
    const host=$('sj-admin-content');if(!host||host.dataset.kenvueObserver)return;
    host.dataset.kenvueObserver='1';
    const obs=new MutationObserver(()=>mountWorldAdmin());
    obs.observe(host,{childList:true,subtree:true});
    mountWorldAdmin();
  }
  const originalAdminInit=window.salaJuegosAdminInit;
  if(originalAdminInit)window.salaJuegosAdminInit=async function(){await originalAdminInit();observeAdmin();};
  const bodyObserver=new MutationObserver(()=>{if($('sj-admin-content'))observeAdmin();});
  bodyObserver.observe(document.body,{childList:true,subtree:true});
  window.addEventListener('load',()=>renderMap());
})();
