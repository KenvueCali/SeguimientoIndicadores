/* Navegación unificada y persistente para el centro de control de juegos. */
(function(){
  const $=id=>document.getElementById(id);
  function style(){
    if($('sj-admin-organizer-style'))return;
    const s=document.createElement('style');s.id='sj-admin-organizer-style';
    s.textContent=`
      #sj-admin-content{min-width:0}
      #sj-admin-content>.card:first-child{position:sticky;top:8px;z-index:30;background:var(--card);box-shadow:0 8px 22px rgba(15,42,67,.10);border:1px solid var(--line);padding:12px 14px;margin-bottom:14px}
      #sj-admin-content nav[aria-label="Secciones de administración de juegos"]{display:flex;gap:7px;flex-wrap:nowrap;overflow-x:auto;overscroll-behavior-x:contain;padding:3px 1px 7px;scrollbar-width:thin}
      #sj-admin-content nav[aria-label="Secciones de administración de juegos"] button{flex:0 0 auto;display:inline-flex;align-items:center;gap:7px;min-height:40px;padding:8px 13px;border-radius:10px;white-space:nowrap}
      #sj-admin-content nav[aria-label="Secciones de administración de juegos"] button:not(.sec){background:var(--ink);color:#fff;border-color:var(--ink)}
      #sj-admin-content nav[aria-label="Secciones de administración de juegos"] button.sec{background:var(--bg);color:var(--ink);border:1px solid var(--line)}
      #sj-admin-content nav[aria-label="Secciones de administración de juegos"] button:focus-visible{outline:3px solid var(--kenvue-teal);outline-offset:2px}
      #sj-admin-content section[id^="sj-admin-"]{scroll-margin-top:150px;min-width:0}
      #sj-admin-content .card{scroll-margin-top:150px}
      @media(max-width:650px){#sj-admin-content>.card:first-child{top:4px;padding:10px}#sj-admin-content nav[aria-label="Secciones de administración de juegos"]{margin-right:-4px}}
    `;
    document.head.appendChild(s);
  }
  function observe(){
    const host=$('sj-admin-content');if(!host)return;
    style();
    if(host.dataset.sjUnifiedObserver)return;
    host.dataset.sjUnifiedObserver='1';
    host.addEventListener('click',e=>{
      const button=e.target.closest('[data-sj-admin-tab]');
      if(!button)return;
      const selected=button.getAttribute('data-sj-admin-tab');
      if(selected)window.salaJuegosAdminSelect?.(selected);
    });
  }
  const bodyObserver=new MutationObserver(()=>observe());
  bodyObserver.observe(document.body,{childList:true,subtree:true});
  window.addEventListener('load',observe);
  observe();
})();