(function(){
  const steps=[...document.querySelectorAll('google-codelab-step')];
  const items=[...document.querySelectorAll('#drawer ol li')];
  const root=document.querySelector('google-codelab');
  const prev=document.getElementById('previous-step'), next=document.getElementById('next-step'), done=document.getElementById('done');
  let cur=0;
  function show(i){
    cur=Math.max(0,Math.min(steps.length-1,i));
    history.replaceState(null,'','#'+cur);
    steps.forEach((s,k)=>k===cur?s.setAttribute('selected',''):s.removeAttribute('selected'));
    items.forEach((s,k)=>{k===cur?s.setAttribute('selected',''):s.removeAttribute('selected');k<cur?s.setAttribute('completed',''):s.removeAttribute('completed')});
    const left=MINS.slice(cur).reduce((a,b)=>a+b,0);
    document.getElementById('left').textContent=(left>0?left:'0')+' min remaining';
    cur===0?prev.setAttribute('disabled',''):prev.removeAttribute('disabled');
    next.style.display=cur===steps.length-1?'none':'';
    done.style.display=cur===steps.length-1?'':'none';
    steps[cur].scrollTop=0; root.removeAttribute('drawer--open');
  }
  items.forEach((li,k)=>li.querySelector('a').addEventListener('click',e=>{e.preventDefault();show(k)}));
  prev.addEventListener('click',e=>{e.preventDefault();show(cur-1)});
  next.addEventListener('click',e=>{e.preventDefault();show(cur+1)});
  done.addEventListener('click',e=>{e.preventDefault();show(0)});
  document.getElementById('menu').addEventListener('click',e=>{e.preventDefault();root.toggleAttribute('drawer--open')});
  document.addEventListener('keydown',e=>{if(e.key==='ArrowRight')show(cur+1);if(e.key==='ArrowLeft')show(cur-1)});
  document.querySelectorAll('.copy').forEach(b=>b.addEventListener('click',()=>{
    navigator.clipboard&&navigator.clipboard.writeText(b.parentElement.querySelector('pre').innerText);
    b.style.opacity=1;setTimeout(()=>b.style.opacity='',1200)}));
  show(+(location.hash.slice(1)||0));
})();
