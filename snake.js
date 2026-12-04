/* Snake · Sala de juegos Kenvue */
(function(){
 'use strict';
 const $=id=>document.getElementById(id), esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 let state=null,admin=null,level=null,session=null,timer=null,canvas=null,ctx=null,snake=[],food=null,got=0,running=false,ending=false,dir={x:1,y:0},nextDir={x:1,y:0},bgImg=null,appleImg=null;
 const COLS=24,ROWS=16,CELL=25;
 const ctxApp=()=>window.getSalaJuegosContext?window.getSalaJuegosContext():null;
 const rpc=(name,args)=>window.rpc(name,args);
 function userBlock(){
  const original=window.__snakeOriginalHtml?window.__snakeOriginalHtml():'';
  return '<div class="card" style="padding:12px"><div class="row"><div><b>🎮 Sala de juegos</b><div class="mute">Selecciona el juego que quieres disfrutar.</div></div><div class="row"><button type="button" id="snake-tab-flappy" class="sec" onclick="salaSnakeShow(\'flappy\')">🐤 Flappy Bird</button><button type="button" id="snake-tab-snake" onclick="salaSnakeShow(\'snake\')">🐍 Snake</button><button type="button" class="sec" onclick="salaSnakeShow(\'mecanografia\')">⌨️ Mecanografía</button></div></div></div>'+
   '<div id="snake-flappy-view">'+original+'</div><div id="snake-view" style="display:none">'+gameHtml()+'</div><div id="snake-mecanografia-view" style="display:none"><div class="card"><b>⌨️ Mecanografía</b><p class="mute">Abre el juego desde la sección de Mecanografía de la sala de juegos.</p></div></div>';
 }
 function gameHtml(){
  return '<div class="card" style="background:linear-gradient(135deg,#123d37,#1d7664);color:#fff;border:0"><div class="row"><div><div style="font-size:.78rem;letter-spacing:.1em;text-transform:uppercase;opacity:.8">Juego 03 · Sala de juegos</div><h2 style="font-size:1.8rem;color:#fff;margin:4px 0">🐍 Snake</h2><p style="margin:0;color:#d8f3ec">Come todas las manzanas sin chocar y completa los tres niveles.</p></div><div style="font-size:3rem">🍎</div></div></div>'+
  '<div class="stats"><div><b id="snake-points">0</b><span>Puntos ganados</span></div><div><b id="snake-progress">0/3</b><span>Niveles superados</span></div><div><b id="snake-bonus">Pendiente</b><span>Bonificación final</span></div><div><b>20</b><span>Máximo de puntos</span></div></div>'+
  '<div class="card"><b>Selecciona un nivel</b><p class="mute">Cada nivel tiene una imagen de escenario y una manzana definidas por el administrador.</p><div id="snake-levels" style="display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:10px;margin-top:10px"></div></div>'+
  '<div class="card"><div class="row"><div><b id="snake-level-title">Elige un nivel disponible</b><div class="mute" id="snake-instructions">Usa las flechas o WASD para mover la serpiente.</div></div><span class="tag" id="snake-counter">0 / 0 manzanas</span></div>'+
  '<div style="position:relative;margin-top:12px;border-radius:12px;overflow:hidden;background:#173d35"><canvas id="snake-canvas" width="600" height="400" style="display:block;width:100%;height:auto;touch-action:none" aria-label="Juego Snake. Usa las flechas o WASD para mover la serpiente."></canvas><div id="snake-overlay" style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;text-align:center;padding:20px;background:rgba(0,0,0,.34)"><div style="background:rgba(255,255,255,.95);color:#173d35;padding:18px;border-radius:14px;max-width:320px"><b>🐍 ¡Prepárate!</b><p style="margin:5px 0 12px">Selecciona un nivel y pulsa comenzar.</p><button id="snake-start" onclick="salaSnakeStart()">▶ Comenzar</button></div></div></div>'+
  '<div class="row" style="margin-top:12px"><span class="mute">Controles: flechas / WASD · En móvil: desliza sobre el tablero</span><button class="sec" onclick="salaSnakeReset()">Reiniciar partida</button></div><p id="snake-message" class="mute" aria-live="polite"></p></div>'+
  '<div class="card"><b>Recompensas</b><p class="mute">5 puntos por cada nivel completado y 5 puntos adicionales al superar los tres niveles. Las recompensas se registran una sola vez: máximo 20 puntos.</p></div>';
 }
 function show(which){
  const f=$('snake-flappy-view'),s=$('snake-view'),m=$('snake-mecanografia-view');
  if(f)f.style.display=which==='flappy'?'block':'none';if(s)s.style.display=which==='snake'?'block':'none';if(m)m.style.display=which==='mecanografia'?'block':'none';
  ['flappy','snake'].forEach(k=>{const b=$('snake-tab-'+k);if(b){b.classList.toggle('on',k===which);b.classList.toggle('sec',k!==which);}});
  if(which==='snake'){renderLevels();draw();}
  if(which==='mecanografia'){if(window.mecanografiaInit)window.mecanografiaInit();}
 }
 function renderLevels(){
  const host=$('snake-levels');if(!host||!state)return;
  host.innerHTML=(state.levels||[]).map(l=>'<button type="button" '+(!l.unlocked?'disabled':'')+' class="'+(level&&level.level===l.level?'':'sec')+'" onclick="salaSnakeChoose('+l.level+')" style="text-align:left;white-space:normal;min-height:100px;position:relative;overflow:hidden">'+(l.background?'<span style="position:absolute;inset:0;background:linear-gradient(0deg,rgba(0,0,0,.68),rgba(0,0,0,.08)),url(&quot;'+l.background+'&quot;) center/cover"></span>':'')+'<span style="position:relative;color:'+(l.background?'white':'inherit')+'"><b>'+(l.completed?'✓ ':'')+esc(l.name)+'</b><small style="display:block;margin-top:5px">'+(l.completed?'Completado':l.unlocked?'Disponible':'Bloqueado')+' · '+l.apples+' manzanas</small></span></button>').join('');
  $('snake-points').textContent=state.points||0;$('snake-progress').textContent=(state.completed_count||0)+'/3';$('snake-bonus').textContent=state.bonus_awarded?'Ganada':'Pendiente';
 }
 async function loadUser(){
  const c=ctxApp();if(!c?.S?.ced)return;
  state=await rpc('snake_usuario',{p_ced:c.S.ced,p_clave:c.S.clave});
  if(level){level=(state.levels||[]).find(x=>x.level===level.level)||null;}
  renderLevels();
  canvas=$('snake-canvas');if(canvas){ctx=canvas.getContext('2d');bindControls();draw();}
 }
 function choose(n){
  const l=(state?.levels||[]).find(x=>x.level===n);if(!l||!l.unlocked)return;
  if(running)return alert('Termina o reinicia la partida actual antes de cambiar de nivel.');
  level=l;$('snake-level-title').textContent=l.name;$('snake-instructions').textContent='Recoge '+l.apples+' manzanas. Evita las paredes y tu propio cuerpo.';
  $('snake-counter').textContent='0 / '+l.apples+' manzanas';renderLevels();loadImages();draw();overlay('Nivel '+l.level+': '+l.name+' · '+l.apples+' manzanas');
 }
 function loadImages(){
  bgImg=null;appleImg=null;
  if(level?.background){const im=new Image();im.onload=()=>{bgImg=im;draw();};im.src=level.background;}
  if(level?.apple){const im=new Image();im.onload=()=>{appleImg=im;draw();};im.src=level.apple;}
 }
 function overlay(msg){
  const el=$('snake-overlay');if(!el)return;el.style.display='flex';el.innerHTML='<div style="background:rgba(255,255,255,.96);color:#173d35;padding:18px;border-radius:14px;max-width:320px"><b>'+esc(msg)+'</b><p style="margin:8px 0 12px">Usa las flechas o WASD para dirigir la serpiente.</p><button id="snake-start" onclick="salaSnakeStart()">▶ Comenzar</button></div>';
 }
 function bindControls(){
  if(!canvas||canvas.dataset.bound)return;canvas.dataset.bound='1';
  canvas.addEventListener('touchstart',e=>{const t=e.touches[0];canvas.dataset.tx=t.clientX;canvas.dataset.ty=t.clientY;},{passive:true});
  canvas.addEventListener('touchend',e=>{const t=e.changedTouches[0],dx=t.clientX-Number(canvas.dataset.tx),dy=t.clientY-Number(canvas.dataset.ty);if(Math.abs(dx)>Math.abs(dy))setDirection(dx>0?1:3);else setDirection(dy>0?2:0);},{passive:true});
  document.addEventListener('keydown',e=>{if(!$('snake-view')||$('snake-view').style.display==='none')return;const k=e.key.toLowerCase();const map={arrowup:0,w:0,arrowright:1,d:1,arrowdown:2,s:2,arrowleft:3,a:3};if(map[k]!==undefined){e.preventDefault();setDirection(map[k]);}});
 }
 function setDirection(d){const dirs=[{x:0,y:-1},{x:1,y:0},{x:0,y:1},{x:-1,y:0}],v=dirs[d];if(v.x!==-dir.x||v.y!==-dir.y)nextDir=v;}
 function spawnFood(){
  let p,tries=0;do{p={x:Math.floor(Math.random()*COLS),y:Math.floor(Math.random()*ROWS)};tries++;}while(snake.some(s=>s.x===p.x&&s.y===p.y)&&tries<1000);return p;
 }
 function draw(){
  if(!ctx||!canvas)return;const w=canvas.width,h=canvas.height;
  if(bgImg&&bgImg.complete&&bgImg.naturalWidth)ctx.drawImage(bgImg,0,0,w,h);else{ctx.fillStyle='#d5eee1';ctx.fillRect(0,0,w,h);ctx.fillStyle='rgba(20,90,60,.08)';for(let y=0;y<h;y+=40)for(let x=0;x<w;x+=40)ctx.fillRect(x,y,20,20);}
  if(!snake.length){ctx.fillStyle='#17654e';ctx.font='bold 24px system-ui';ctx.textAlign='center';ctx.fillText('🐍 SNAKE',w/2,h/2);return;}
  if(food){const x=food.x*CELL,y=food.y*CELL;if(appleImg&&appleImg.complete&&appleImg.naturalWidth)ctx.drawImage(appleImg,x+1,y+1,CELL-2,CELL-2);else{ctx.font='22px system-ui';ctx.textAlign='center';ctx.fillText('🍎',x+CELL/2,y+CELL-4);}}
  snake.forEach((p,i)=>{ctx.fillStyle=i===0?'#075f3e':'#1a9b65';ctx.fillRect(p.x*CELL+1,p.y*CELL+1,CELL-2,CELL-2);ctx.strokeStyle='rgba(255,255,255,.4)';ctx.strokeRect(p.x*CELL+1,p.y*CELL+1,CELL-2,CELL-2);if(i===0){ctx.fillStyle='white';ctx.fillRect(p.x*CELL+6,p.y*CELL+6,4,4);ctx.fillRect(p.x*CELL+15,p.y*CELL+6,4,4);}});
 }
 async function start(){
  if(!level)return alert('Selecciona un nivel disponible.');if(running)return;
  try{const c=ctxApp();session=await rpc('snake_iniciar',{p_ced:c.S.ced,p_clave:c.S.clave,p_nivel:level.level});snake=[{x:Math.floor(COLS/2),y:Math.floor(ROWS/2)},{x:Math.floor(COLS/2)-1,y:Math.floor(ROWS/2)},{x:Math.floor(COLS/2)-2,y:Math.floor(ROWS/2)}];dir={x:1,y:0};nextDir={x:1,y:0};got=0;food=spawnFood();running=true;ending=false;$('snake-overlay').style.display='none';$('snake-message').textContent='¡En marcha! Recoge todas las manzanas.';$('snake-counter').textContent='0 / '+level.apples+' manzanas';timer=setInterval(tick,125);draw();}catch(e){alert(e.message||'No se pudo iniciar el nivel.');}
 }
 function tick(){
  if(!running||!level)return;dir=nextDir;
  const head={x:snake[0].x+dir.x,y:snake[0].y+dir.y};
  if(head.x<0||head.y<0||head.x>=COLS||head.y>=ROWS||snake.some(p=>p.x===head.x&&p.y===head.y)){fail();return;}
  snake.unshift(head);
  if(food&&head.x===food.x&&head.y===food.y){got++;$('snake-counter').textContent=got+' / '+level.apples+' manzanas';if(got>=level.apples){win();return;}food=spawnFood();}else snake.pop();
  draw();
 }
 function fail(){
  running=false;clearInterval(timer);timer=null;overlay('¡Fin de la partida! La serpiente chocó.');$('snake-message').textContent='No completaste el nivel. No se entregaron puntos. Puedes intentarlo nuevamente.';
 }
 async function win(){
  if(ending)return;ending=true;running=false;clearInterval(timer);timer=null;
  try{
   const c=ctxApp(),r=await rpc('snake_finalizar',{p_ced:c.S.ced,p_clave:c.S.clave,p_sesion:session,p_manzanas:got});
   $('snake-message').textContent='¡Nivel completado! +'+r.points_earned+' puntos'+(r.bonus_points?' (incluye 5 puntos de bonificación por completar los tres niveles)':'')+'.';
   await loadUser();const next=(state.levels||[]).find(x=>x.level===level.level+1&&x.unlocked);
   overlay('¡Nivel completado! +'+r.points_earned+' puntos');
   if(r.bonus_points)alert('¡Felicidades! Completaste los tres niveles y recibiste 5 puntos extra. Total del juego: 20 puntos.');
  }catch(e){overlay('No se pudo validar el nivel');$('snake-message').textContent=e.message||'Error al guardar el resultado.';}
  ending=false;
 }
 function reset(){if(running){running=false;clearInterval(timer);timer=null;}session=null;got=0;snake=[];food=null;draw();if(level)overlay('Partida reiniciada');}
 function adminBlock(){return '<div class="card" id="snake-admin-root"><h2 style="margin-top:0">🐍 Snake · Configuración de administrador</h2><p class="mute">Configura los tres niveles. Cada nivel utiliza una imagen de escenario y una imagen de manzana. Los usuarios solo pueden jugar con las imágenes publicadas por el administrador.</p><div id="snake-admin-levels">Cargando niveles…</div><p class="mute">Las imágenes se optimizan en el navegador antes de guardarse. Formatos: PNG, JPG o WebP.</p></div>';}
 function imageToData(file){
  return new Promise((resolve,reject)=>{if(!file||!/^image\/(png|jpeg|webp)$/.test(file.type))return reject(new Error('Selecciona una imagen PNG, JPG o WebP.'));const reader=new FileReader();reader.onload=()=>{const im=new Image();im.onload=()=>{const scale=Math.min(1,1000/Math.max(im.width,im.height));const c=document.createElement('canvas');c.width=Math.round(im.width*scale);c.height=Math.round(im.height*scale);c.getContext('2d').drawImage(im,0,0,c.width,c.height);resolve(c.toDataURL('image/webp',.78));};im.onerror=()=>reject(new Error('Imagen no válida.'));im.src=reader.result;};reader.onerror=()=>reject(new Error('No se pudo leer la imagen.'));reader.readAsDataURL(file);});
 }
 async function adminLoad(){
  const c=ctxApp();if(!c?.S?.clave)return;admin=await rpc('snake_admin_estado',{p_admin:c.S.clave});renderAdmin();
 }
 function renderAdmin(){
  const host=$('snake-admin-levels');if(!host||!admin)return;
  host.innerHTML=(admin.levels||[]).map(l=>'<section style="padding:12px 0;border-top:1px solid var(--line)"><div class="row"><b>Nivel '+l.level+' · '+esc(l.name)+'</b><span class="tag">'+(l.active?'Activo':'Inactivo')+'</span></div><label>Nombre</label><input id="snake-name-'+l.level+'" maxlength="60" value="'+esc(l.name)+'"><div class="row" style="align-items:flex-start"><div style="flex:1;min-width:210px"><label>Imagen del escenario</label><input id="snake-bg-'+l.level+'" type="file" accept="image/png,image/jpeg,image/webp"><img src="'+(l.background||'')+'" id="snake-bg-preview-'+l.level+'" style="display:'+(l.background?'block':'none')+';width:100%;max-height:130px;object-fit:cover;border-radius:8px"></div><div style="flex:1;min-width:150px"><label>Imagen de la manzana</label><input id="snake-apple-'+l.level+'" type="file" accept="image/png,image/jpeg,image/webp"><img src="'+(l.apple||'')+'" id="snake-apple-preview-'+l.level+'" style="display:'+(l.apple?'block':'none')+';width:72px;height:72px;object-fit:contain"></div></div><label>Cantidad de manzanas que debe recoger</label><input id="snake-count-'+l.level+'" type="number" min="1" max="100" value="'+l.apples+'"><button type="button" onclick="salaSnakeSaveLevel('+l.level+')">Guardar nivel '+l.level+'</button></section>').join('');
 }
 async function saveLevel(n){
  try{const l=admin.levels.find(x=>x.level===n),bgFile=$('snake-bg-'+n).files[0],apFile=$('snake-apple-'+n).files[0];const bg=bgFile?await imageToData(bgFile):l.background,apple=apFile?await imageToData(apFile):l.apple;const count=Number($('snake-count-'+n).value),name=$('snake-name-'+n).value.trim();if(!name||!Number.isInteger(count)||count<1||count>100)throw new Error('Verifica el nombre y la cantidad de manzanas (1 a 100).');const c=ctxApp();await rpc('snake_admin_save_level',{p_admin:c.S.clave,p_nivel:n,p_nombre:name,p_fondo:bg||'',p_manzana:apple||'',p_cantidad:count,p_activa:true});await adminLoad();alert('Nivel '+n+' actualizado.');}catch(e){alert(e.message||'No se pudo guardar el nivel.');}
 }
 const oldHtml=window.salaJuegosHtml,oldInit=window.salaJuegosInit,oldAdminHtml=window.salaJuegosAdminHtml,oldAdminInit=window.salaJuegosAdminInit;
 window.__snakeOriginalHtml=oldHtml;
 window.salaJuegosHtml=userBlock;
 window.salaJuegosInit=async function(){await oldInit?.();try{await loadUser();}catch(e){const m=$('snake-message');if(m)m.textContent=e.message;}};
 window.salaJuegosAdminHtml=function(){return (oldAdminHtml?oldAdminHtml():'')+adminBlock();};
 window.salaJuegosAdminInit=async function(){await oldAdminInit?.();try{await adminLoad();}catch(e){const h=$('snake-admin-levels');if(h)h.textContent=e.message;}};
 window.salaSnakeShow=show;window.salaSnakeChoose=choose;window.salaSnakeStart=start;window.salaSnakeReset=reset;window.salaSnakeSaveLevel=saveLevel;
})();