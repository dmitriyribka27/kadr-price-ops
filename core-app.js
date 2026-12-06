'use strict';
(function(){
const URL='https://ontagqoxspgtqzvkpijl.supabase.co';
const KEY='sb_publishable_lTVROEXPGaLKgiL1WP6jwg_7qaiEWdP';
const $=id=>document.getElementById(id);
const h=s=>String(s==null?'':s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const money=x=>x===null||x===undefined||x===''?'—':Number(x).toLocaleString('ru-RU',{minimumFractionDigits:2,maximumFractionDigits:2})+' ₾';
const val=x=>x==null||x===''?'—':String(x);
const date=x=>{if(!x)return '—';const d=new Date(x);return Number.isFinite(d.valueOf())?d.toLocaleDateString('ru-RU',{timeZone:'Asia/Tbilisi'}):String(x)};
const FIELDS={
orders:[['id','ID'],['status','статус'],['product','продукт'],['agreed_price','согласовано'],['next_action','следующий шаг']],
financials:[['id','заказ'],['agreed_price','согласовано'],['received','получено'],['tips','чаевые'],['debt','долг'],['actual_profit','прибыль']],
payments:[['id','ID'],['order_id','заказ'],['effective_date','дата'],['received','получено'],['tips','чаевые']],
expenses:[['id','ID'],['order_id','заказ'],['category','категория'],['amount','сумма'],['fact_type','вид']],
production:[['id','ID'],['order_id','заказ'],['sku','материал'],['good_sheets','годные'],['waste_sheets','брак'],['ink_cost','чернила']],
stock:[['id','SKU'],['name','материал'],['received','приход'],['written_off','списано'],['balance','остаток'],['control','контроль'],['counted_quantity','подсчитано'],['counted_on','дата подсчёта']],
inventory:[['id','ID'],['sku','SKU'],['counted_on','дата'],['quantity','подсчитано'],['evidence','основание'],['reason','причина пересчёта']],
catalog:[['id','SKU'],['category','категория'],['name','позиция'],['price_model','модель'],['status','статус']],
materials:[['id','ID'],['name','материал'],['format','формат'],['pack_price','упаковка'],['status','статус']],
design:[['id','ID'],['order_id','заказ'],['title','задача'],['status','статус'],['deadline','срок'],['assignee','ответственный']],
content:[['id','ID'],['platform','канал'],['topic','тема'],['status','статус'],['effective_date','дата']],
content_metrics:[['id','ID'],['content_id','публикация'],['measured_on','дата замера'],['views','просмотры'],['reactions','реакции'],['leads','обращения']],
calendar:[['id','ID'],['title','событие'],['due_at','когда'],['kind','тип'],['status','статус'],['assignee','ответственный']],
decisions:[['id','ID'],['area','область'],['decision','решение'],['status','статус']],
clients:[['name','клиент'],['contact','контакт'],['channel','канал']],
receipts:[['id','ID'],['sku','SKU'],['quantity','количество'],['status','статус']],
writeoffs:[['id','ID'],['sku','SKU'],['quantity','количество'],['status','статус']]
};
const TABS=[['orders','CRM'],['financials','финансы'],['payments','платежи'],['production','производство'],['stock','склад'],['inventory','инвентаризация'],['catalog','прайс'],['expenses','расходы'],['design','дизайн'],['calendar','календарь'],['content','контент'],['content_metrics','метрики контента'],['decisions','решения'],['clients','клиенты'],['materials','материалы'],['receipts','приход'],['writeoffs','списания']];
let access=null,refresh=null,who=null,tab='orders',cache={},filter='',loadGeneration=0;
let selftestStarted=false;
function saved(){try{const raw=sessionStorage.getItem('kadr-core-session');return raw?JSON.parse(raw):null}catch{return null}}
function persist(){try{if(access&&refresh)sessionStorage.setItem('kadr-core-session',JSON.stringify({access,refresh}));else sessionStorage.removeItem('kadr-core-session')}catch{}}
async function request(path,opts={}){
 const headers={'apikey':KEY,'Content-Type':'application/json'};
 if(access)headers.Authorization='Bearer '+access;
 let res=await fetch(URL+path,{method:opts.method||'GET',headers,body:opts.body?JSON.stringify(opts.body):undefined,cache:'no-store'});
 if(res.status===401&&refresh&&opts.retry!==false){
   const ok=await renew();
   if(ok){headers.Authorization='Bearer '+access;res=await fetch(URL+path,{method:opts.method||'GET',headers,body:opts.body?JSON.stringify(opts.body):undefined,cache:'no-store'});}
 }
 const json=await res.json().catch(()=>({}));
 if(!res.ok)throw Error(json.msg||json.error_description||json.message||('HTTP '+res.status));
 return json;
}
async function renew(){
 if(!refresh)return false;
 try{const res=await fetch(URL+'/auth/v1/token?grant_type=refresh_token',{method:'POST',headers:{'apikey':KEY,'Content-Type':'application/json'},body:JSON.stringify({refresh_token:refresh}),cache:'no-store'});
 if(!res.ok)throw Error('refresh failed');
 const data=await res.json();access=data.access_token;refresh=data.refresh_token;persist();return true
 }catch{access=refresh=null;persist();return false}
}
async function signIn(email,password){
 const data=await request('/auth/v1/token?grant_type=password',{method:'POST',body:{email,password},retry:false});
 access=data.access_token;refresh=data.refresh_token;persist();
 try{await session()}catch(e){access=refresh=null;persist();throw e}
}
async function session(){who=await request('/rest/v1/rpc/kadr_session',{method:'POST',body:{}});return who}
async function read(resource){
 let result=[],after=null;
 for(let page=0;page<100;page++){
  const chunk=await request('/rest/v1/rpc/kadr_read',{method:'POST',body:{resource,after_id:after,page_size:200}});
  if(!Array.isArray(chunk))throw Error('некорректный ответ сервера');
  result=result.concat(chunk);if(chunk.length<200)return result;
  const next=chunk[chunk.length-1].id;if(next==null||next===after)throw Error('ошибка пагинации');after=String(next);
 }
 throw Error('превышен предел страниц, данные не показаны полностью');
}
function app(){
 $('identity').textContent=who.name+' · '+who.role;
 $('logout').hidden=false;$('navigation').hidden=false;
 $('navigation').innerHTML=TABS.map(([key,name])=>'<button class="tab" type="button" data-tab="'+key+'" aria-selected="'+(tab===key)+'">'+h(name)+'</button>').join('');
 $('navigation').querySelectorAll('button').forEach(b=>b.onclick=()=>{tab=b.dataset.tab;filter='';app();load()});
 $('logout').onclick=signOut;
 $('root').innerHTML='<div class="split"><div><h1>'+h(TABS.find(x=>x[0]===tab)[1])+'</h1><p class="muted">данные Supabase · доступ по роли</p></div><span class="pill '+(who.writes_enabled?'ok':'')+'">'+(who.writes_enabled?'запись включена':'только просмотр · миграция')+'</span></div><div id="status" role="status" class="muted">загрузка…</div><section id="view"></section>';
}
async function load(force=false){
 const requestedTab=tab;
 const generation=++loadGeneration;
 const status=$('status');if(status)status.textContent='загрузка данных…';
 try{
  if(force||!cache[requestedTab])cache[requestedTab]=await read(requestedTab);
  // Do not show results from a previously selected tab after rapid navigation.
  if(generation!==loadGeneration||requestedTab!==tab||!who)return;
  render();$('status').textContent='записей: '+cache[requestedTab].length;
 }catch(e){
  if(generation!==loadGeneration||requestedTab!==tab||!who)return;
  $('status').textContent='';
  $('view').innerHTML='<p class="alert error" role="alert">'+h(e.message)+'</p><button class="btn subtle" id="retry">повторить</button>';
  $('retry').onclick=()=>load(true);
 }
}
function fmt(key,x){if(key==='agreed_price'||key==='amount'||key==='received'||key==='tips'||key==='debt'||key==='actual_profit'||key==='pack_price'||key==='ink_cost')return money(x);if(key==='effective_date'||key==='counted_on'||key==='measured_on')return date(x);if(key==='due_at'||key==='deadline')return x?new Date(x).toLocaleString('ru-RU',{timeZone:'Asia/Tbilisi',day:'2-digit',month:'2-digit',year:'numeric',hour:'2-digit',minute:'2-digit'}):'—';return val(x)}
function render(){
 const createMap={orders:'create_order',clients:'create_client',payments:'record_payment',expenses:'record_expense',receipts:'record_receipt',writeoffs:'record_writeoff',production:'record_production',inventory:'record_inventory_count',design:'create_design_task',content:'create_content',decisions:'record_decision'};
 const createAction=createMap[tab];
 const canPreview=['admin','operator'].includes(who.role);
 const actionButton=createAction&&canPreview&&(!window.KadrCoreForms.specs[createAction].admin||who.role==='admin')?'<button class="btn brand" id="create">'+(who.writes_enabled?'новая запись':'форма (запись закрыта)')+'</button>':'';
 const raw=cache[tab]||[],data=tab==='calendar'?[...raw].sort((a,b)=>new Date(a.due_at)-new Date(b.due_at)):raw,cols=FIELDS[tab]||[['id','ID']];
 const q=filter.trim().toLocaleLowerCase('ru');
 const rows=q?data.filter(row=>Object.values(row).some(x=>typeof x==='string'&&x.toLocaleLowerCase('ru').includes(q))):data;
 const stat=tab==='orders'?[
   ['обращений',data.length],['согласовано',money(data.reduce((s,x)=>s+(Number(x.agreed_price)||0),0))],
   ['в работе',data.filter(x=>x.status==='В работе').length],['ожидают ответа',data.filter(x=>x.status==='Ждём ответа').length]
 ]:tab==='payments'?[['записей',data.length],['поступления',money(data.reduce((s,x)=>s+(Number(x.received)||0),0))],['чаевые',money(data.reduce((s,x)=>s+(Number(x.tips)||0),0))]]:tab==='stock'?[['SKU',data.length],['полная история',data.filter(x=>x.history_complete).length],['требуют инвентаризации',data.filter(x=>!x.history_complete).length]]:[['записей',data.length]];
 $('view').innerHTML='<div class="stats">'+stat.map(x=>'<div class="stat"><span class="muted">'+h(x[0])+'</span><strong>'+h(x[1])+'</strong></div>').join('')+'</div>'+
 '<section class="panel"><div class="toolbar"><div class="row"><h2>реестр</h2><span class="pill">'+rows.length+' из '+data.length+'</span></div><div class="row"><label class="sr" for="search">поиск</label><input id="search" type="search" value="'+h(filter)+'" placeholder="поиск по реестру" autocomplete="off"><button class="btn subtle" id="reload">обновить</button>'+actionButton+'</div></div>'+
 (!data.length?'<p class="muted">записей пока нет</p>':'<div class="table-wrap"><table><thead><tr>'+cols.map(x=>'<th>'+h(x[1])+'</th>').join('')+'</tr></thead><tbody id="items">'+rowHTML(rows,cols)+'</tbody></table></div>')+'</section>'+
 '<p class="muted" style="font-size:12px;margin-top:16px">неподтверждённые затраты и остатки отображаются как «—». изменение данных доступно только через проверенные операции CORE после завершения миграции.</p>';
 $('search').oninput=e=>{filter=e.target.value;const filtered=filter.trim()?data.filter(row=>Object.values(row).some(x=>typeof x==='string'&&x.toLocaleLowerCase('ru').includes(filter.trim().toLocaleLowerCase('ru')))):data;const table=$('items');if(table)table.innerHTML=rowHTML(filtered,cols);bindRows();};
 $('reload').onclick=()=>load(true);if(actionButton)$('create').onclick=()=>openAction(createAction);bindRows();
 if(tab==='orders'&&!selftestStarted&&new URLSearchParams(location.search).get('selftest')==='1'){
   selftestStarted=true;
   const panel=document.createElement('section');panel.className='panel';panel.id='core-selftest';
   panel.setAttribute('role','status');panel.innerHTML='<h2>диагностика CORE</h2><p>проверяем вход, серверные операции и откат тестовых данных…</p>';
   $('view').prepend(panel);
   request('/rest/v1/rpc/kadr_selftest',{method:'POST',body:{}})
    .then(result=>{
      if(!result||result.ok!==true||result.persistent_records_added!==0)throw Error('неожиданный ответ сервера');
      panel.innerHTML='<h2>диагностика CORE: успешно</h2><p>администратор подтверждён; создание клиента, заказа, согласование цены и тестовый платёж выполнены и отменены внутри транзакции. записей добавлено: 0. рабочая запись по-прежнему закрыта.</p>';
    })
    .catch(err=>{panel.innerHTML='<h2>диагностика CORE: ошибка</h2><p>'+h(err.message)+'</p><p>рабочие данные не изменены. передай текст ошибки разработчику.</p>'});
 }

}
function rowHTML(rows,cols){return rows.map((r,i)=>'<tr data-id="'+h(r.id)+'" data-i="'+i+'" tabindex="0">'+cols.map(([k])=>'<td>'+h(fmt(k,r[k]))+'</td>').join('')+'</tr>').join('')}
function bindRows(){document.querySelectorAll('#items tr').forEach(el=>{const open=()=>{const id=el.dataset.id;const list=cache[tab]||[];const row=list.find(r=>String(r.id)===id);if(row)show(row)};el.onclick=open;el.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();open()}}})}
async function openAction(operation,context={}){
 try{
  await window.KadrCoreForms.open(operation,{who,context,read,send:async (op,request_id,payload)=>request('/rest/v1/rpc/kadr_command',{method:'POST',body:{operation:op,request_id,payload}}),onDone:async()=>{cache={};await load(true)}});
 }catch(e){const target=$('status');if(target)target.textContent='форма недоступна: '+e.message}
}
function show(row){
 const allowed=['admin','operator'].includes(who.role);
 const rowActions=tab==='orders'?['update_order',...(row.agreed_price===null?['agree_order_price']:who.role==='admin'?['amend_order_price']:[]),'change_order_status']:tab==='payments'&&who.role==='admin'?['reverse_payment']:tab==='design'?['update_design_task']:tab==='content'?['update_content','record_content_metrics']:[];
 const actionHtml=allowed&&rowActions.length?'<div class="row" style="margin:18px 0">'+rowActions.map(op=>'<button class="btn subtle" data-operation="'+op+'">'+h(window.KadrCoreForms.specs[op].title)+'</button>').join('')+'</div>':'';
 const parts=Object.entries(row).filter(([k])=>k!=='legacy_fields'&&k!=='price_snapshot'&&k!=='source_row');
 $('drawer-root').innerHTML='<div class="overlay" id="overlay"><aside class="drawer" role="dialog" aria-modal="true" aria-label="подробности записи"><div class="split"><h2>'+h(row.id||row.name||'запись')+'</h2><button class="btn subtle" id="close">закрыть</button></div><p class="muted">источник: Supabase · '+h(tab)+'</p>'+actionHtml+'<div class="detailgrid">'+parts.map(([k,v])=>'<div><small>'+h(k)+'</small><strong>'+h(typeof v==='object'&&v!==null?JSON.stringify(v):val(v))+'</strong></div>').join('')+'</div></aside></div>';
 if(tab==='catalog'){
  const panel=document.createElement('section');panel.className='panel';panel.style.marginTop='18px';
  panel.innerHTML='<h2>проверка тарифа</h2><p class="muted">расчёт по утверждённому прайсу с учётом даты и тиража; не является согласованной ценой клиента</p><div class="row"><label>количество<input id="quote-quantity" type="number" min="1" max="1000000" step="1" value="1"></label><label>дата<input id="quote-date" type="date"></label><button type="button" class="btn subtle" id="quote-request">проверить цену</button></div><div id="quote-result" role="status"></div>';
  $('drawer-root').querySelector('.drawer').append(panel);
  $('quote-date').value=new Date().toLocaleDateString('sv-SE',{timeZone:'Asia/Tbilisi'});
  $('quote-request').onclick=async()=>{
   const quantity=Number($('quote-quantity').value),on=$('quote-date').value;
   if(!Number.isInteger(quantity)||quantity<1||quantity>1000000||!/^\d{4}-\d{2}-\d{2}$/.test(on)){$('quote-result').textContent='укажи корректное количество и дату';return}
   const button=$('quote-request');button.disabled=true;$('quote-result').textContent='расчёт…';
   try{
    const quote=await request('/rest/v1/rpc/kadr_quote',{method:'POST',body:{p_sku:row.id,p_quantity:quantity,p_on:on}});
    const promo=quote.promo_per_sku===null?'':' · акция: '+money(quote.promo_per_sku);
    $('quote-result').innerHTML='<p class="alert"><strong>'+h(money(quote.display_per_sku))+' за '+h(quote.sale_unit||'SKU')+'</strong>'+h(promo)+'<br>'+h(quote.warning)+'</p><p class="muted">версия: '+h(quote.version)+' · пример: '+h(quote.indicative_total===null?'требует отдельной сметы':money(quote.indicative_total))+'</p>';
   }catch(err){$('quote-result').textContent='не удалось получить тариф: '+err.message}
   finally{button.disabled=false}
  };
 }
 const close=()=>{$('drawer-root').innerHTML=''};document.querySelectorAll('[data-operation]').forEach(b=>b.onclick=()=>openAction(b.dataset.operation,row));$('close').onclick=close;$('overlay').onclick=e=>{if(e.target.id==='overlay')close()};$('close').focus();
}
async function signOut(){
 const token=access;access=refresh=null;who=null;cache={};selftestStarted=false;loadGeneration++;persist();
 if(token)fetch(URL+'/auth/v1/logout',{method:'POST',headers:{'apikey':KEY,Authorization:'Bearer '+token}}).catch(()=>{});
 $('navigation').hidden=true;$('logout').hidden=true;$('identity').textContent='закрытый доступ';$('drawer-root').innerHTML='';login();
}
function login(){
 $('root').innerHTML='<section class="login panel"><h1>вход в CORE</h1><p class="muted">доступ только для сотрудников студии, подтверждённых администратором.</p><form id="login-form" class="stack"><label>электронная почта<input name="email" type="email" autocomplete="username" required></label><label>пароль<input name="password" type="password" autocomplete="current-password" required></label><button class="btn brand" type="submit">войти</button></form><p id="login-message" role="alert"></p></section>';
 const reset=document.createElement('button');reset.type='button';reset.className='btn subtle';reset.style.marginTop='12px';reset.textContent='установить или восстановить пароль';
 $('login-form').after(reset);
 reset.onclick=async()=>{
  const email=$('login-form').elements.namedItem('email').value.trim();
  if(!email){$('login-message').textContent='сначала укажи почту';return}
  reset.disabled=true;try{await requestPasswordReset(email);$('login-message').textContent='если адрес зарегистрирован, на почту отправлена ссылка для установки пароля'}
  catch(e){$('login-message').textContent='ошибка запроса: '+e.message}finally{reset.disabled=false}
 };
 $('login-form').onsubmit=async e=>{e.preventDefault();const form=e.currentTarget,btn=form.querySelector('button');btn.disabled=true;$('login-message').textContent='проверка…';try{await signIn(form.elements.namedItem('email').value.trim(),form.elements.namedItem('password').value);form.elements.namedItem('password').value='';app();await load()}catch(err){$('login-message').textContent='вход не выполнен: '+err.message}finally{btn.disabled=false}};
}
async function requestPasswordReset(email){
 const reply=await fetch(URL+'/auth/v1/recover?redirect_to='+encodeURIComponent(location.origin+location.pathname),{
   method:'POST',headers:{'apikey':KEY,'Content-Type':'application/json'},
   body:JSON.stringify({email}),cache:'no-store'
 });
 const data=await reply.json().catch(()=>({}));
 if(!reply.ok)throw Error(data.msg||data.error_description||data.message||'ошибка отправки');
}
function passwordForm(){
 $('navigation').hidden=true;
 $('root').innerHTML='<section class="login panel"><h1>создать пароль</h1><p class="muted">подтверди новый пароль для твоей учётной записи КАДР CORE.</p>'+
 '<form id="password-form" class="stack"><label>новый пароль<input name="password" type="password" minlength="12" autocomplete="new-password" required></label><label>повтори пароль<input name="confirmation" type="password" minlength="12" autocomplete="new-password" required></label><button class="btn brand" type="submit">сохранить пароль</button></form><p id="password-message" role="alert"></p></section>';
 $('password-form').onsubmit=async e=>{
  e.preventDefault();const form=e.currentTarget,pass=form.elements.namedItem('password').value;
  if(pass!==form.elements.namedItem('confirmation').value){$('password-message').textContent='пароли не совпадают';return}
  const button=form.querySelector('button');button.disabled=true;
  try{
   await request('/auth/v1/user',{method:'PUT',body:{password:pass},retry:false});
   await session();app();await load()
  }catch(err){$('password-message').textContent='не получилось сохранить пароль: '+err.message}
  finally{button.disabled=false;form.elements.namedItem('password').value='';form.elements.namedItem('confirmation').value=''}
 };
}
async function init(){
 // GoTrue email invitations and recovery use the URL fragment. Remove secrets
 // from the address immediately; never log them or expose them to any external script.
 const callback=new URLSearchParams(location.hash.replace(/^#/,''));
 if(callback.has('error')||callback.has('error_description')){
  history.replaceState(null,'',location.pathname);
  login();$('login-message').textContent='ссылка подтверждения недействительна: '+(callback.get('error_description')||callback.get('error'));return;
 }
 if(callback.has('access_token')&&callback.has('refresh_token')){
  const intent=callback.get('type');
  access=callback.get('access_token');refresh=callback.get('refresh_token');persist();
  history.replaceState(null,'',location.pathname);
  if(intent==='recovery'||intent==='invite'){passwordForm();return}
  try{await session();app();await load();return}catch(e){access=refresh=null;persist();login();$('login-message').textContent='сессия не принята: '+e.message;return}
 }
 const s=saved();if(s){access=s.access;refresh=s.refresh;try{await session();app();await load();return}catch{access=refresh=null;persist()}}login()
}
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&$('drawer-root').firstChild)$('drawer-root').innerHTML=''});
init();
})();
