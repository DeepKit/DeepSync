document.addEventListener('click', (e)=>{
  const a = e.target.closest('a.top');
  if(a){ e.preventDefault(); window.scrollTo({top:0,behavior:'smooth'}); }
});
