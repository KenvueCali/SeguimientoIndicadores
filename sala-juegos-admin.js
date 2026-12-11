/* Organizador visual de la administración de Sala de Juegos. */
(function(){
  const $=id=>document.getElementById(id);
  function style(){
    if($('sj-admin-organizer-style'))return;
    const s=document.createElement('style');s.id='sj-admin-organizer-style';
    s.textContent='.sj-admin-intro{padding:14px 16px;margin:0 0 12px;border:1px solid var(--line);border-radius:12px;background:linear-gradient(135deg,rgba(14,143,131,.08),var(--card))}.sj-admin-accordion{border:1px solid var(--line);border-radius:12px;background:var(--card);margin:0 0 10px;overflow:hidden}.sj-admin-accordion>summary{cursor:pointer;list-style:none;padding:15px 17px;font-weight:800;display:flex;align-items:center;gap:10px}.sj-admin-accordion>summary::-webkit-details-marker{display:none}.sj-admin-accordion>summary:after{content:"＋";margin-left:auto;color:var(--teal);font-size:1.2rem}.sj-admin-accordion[open]>summary:after{content:"−"}.sj-admin-accordion[open]>summary{border-bottom:1px solid var(--line);background:var(--bg)}.sj-admin-accordion>.card{border:0!important;border-radius:0!important;box-shadow:none!important;margin:0!important}.sj-admin-accordion>.card h2:first-child{margin-top:0}.sj-admin-accordion .sj-admin-accordion{margin:8px 0}';
    document.head.appendChild(s);
  }
  function organize(){
    const host=$('sj-admin-content');if(!host)return;
    style();
    if(!$('sj-admin-organizer-intro'))host.insertAdjacentHTML('afterbegin','<div class="sj-admin-intro" id="sj-admin-organizer-intro"><b>Centro de control · Sala de Juegos</b><div class="mute">Administra cada juego por separado. Abre una sección, realiza sus cambios y guarda antes de pasar a otra.</div><div class="mute" style="margin-top:6px">Orden sugerido: 1. Reglas y recompensas · 2. Niveles y contenido · 3. Mundos e imágenes · 4. Resultados y solicitudes pendientes.</div></div>');
    Array.from(host.children).forEach(card=>{
      if(!card.classList?.contains('card')||card.dataset.sjAccordionWrapped==='1')return;
      const heading=card.querySelector('h2,h3')||card.querySelector('b');
      const title=(heading?.textContent||card.id||'Configuración').trim().replace(/\\s+/g,' ');
      const lower=title.toLocaleLowerCase();
      const icon=/rompecabezas/.test(lower)?'🧩':/mundo|kenvue/.test(lower)?'🌎':/pájaro|ave|catálogo/.test(lower)?'🐦':/récord|resultado|ranking/.test(lower)?'🏆':/recompensa|puntos/.test(lower)?'🎯':/nivel/.test(lower)?'🗺️':'🎮';
      const details=document.createElement('details');details.className='sj-admin-accordion';details.dataset.sjAccordion='1';
      const summary=document.createElement('summary');summary.textContent=icon+' '+title;
      card.dataset.sjAccordionWrapped='1';
      host.insertBefore(details,card);details.appendChild(summary);details.appendChild(card);
      if(!host.querySelector('.sj-admin-accordion[open]'))details.open=true;
    });
    if(!host.dataset.sjSingleOpen){
      host.dataset.sjSingleOpen='1';
      host.addEventListener('toggle',e=>{
        const current=e.target;
        if(current?.matches?.('.sj-admin-accordion')&&current.open){
          host.querySelectorAll('.sj-admin-accordion[open]').forEach(other=>{if(other!==current)other.open=false;});
        }
      },true);
    }
  }
  function observe(){
    const host=$('sj-admin-content');if(!host||host.dataset.sjOrganizerObserver)return;
    host.dataset.sjOrganizerObserver='1';
    const observer=new MutationObserver(()=>organize());
    observer.observe(host,{childList:true});
    organize();
  }
  const previous=window.salaJuegosAdminInit;
  if(previous)window.salaJuegosAdminInit=async function(){await previous();observe();organize();};
  const bodyObserver=new MutationObserver(()=>observe());
  bodyObserver.observe(document.body,{childList:true,subtree:true});
  window.addEventListener('load',()=>{observe();organize();});
})();