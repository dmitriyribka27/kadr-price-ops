'use strict';
(function(){
const API='https://ontagqoxspgtqzvkpijl.supabase.co',KEY='sb_publishable_lTVROEXPGaLKgiL1WP6jwg_7qaiEWdP';
const $=id=>document.getElementById(id),esc=x=>String(x??'').replace(/[&<>"']/g,ch=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch]));
const gel=n=>n==null?'не указано':Number(n).toLocaleString('ru-RU',{minimumFractionDigits:2,maximumFractionDigits:2})+' ₾';
const dtime=s=>s?new Date(s).toLocaleString('ru-RU',{timeZone:'Asia/Tbilisi',day:'numeric',month:'short',hour:'2-digit',minute:'2-digit'}):'не указано';
const iso=s=>new Date(s).toLocaleDateString('sv-SE',{timeZone:'Asia/Tbilisi'});
const today=()=>iso(new Date());
let access=null,refresh=null,user=null,tab='today',manage=null,detail=null,cache={},seq=0,filter='',chosen=today(),month=new Date(today()+'T12:00:00Z');
const menus=['production','stock','inventory','catalog','materials','receipts','writeoffs','expenses','payments','design','tasks','activities','content','content_metrics','decisions','order_items'];
const names={production:'производство',stock:'склад',inventory:'инвентаризация',catalog:'прайс',materials:'материалы',receipts:'приход',writeoffs:'списания',expenses:'расходы',payments:'платежи',design:'дизайн',tasks:'задачи',activities:'общение',content:'контент',content_metrics:'метрики контента',decisions:'решения',order_items:'составы'};
const creates={orders:'create_order',clients:'create_client',production:'record_production',inventory:'record_inventory_count',receipts:'record_receipt',writeoffs:'record_writeoff',expenses:'record_expense',payments:'record_payment',design:'create_design_task',tasks:'create_task',activities:'record_client_activity',content:'create_content',decisions:'record_decision'};
const safe=()=>user&&user.writes_enabled;
const button=(label,act,primary=false,disable=false)=>'<button type="button" class="button '+(primary?'primary':'secondary')+'" data-action="'+esc(act)+'" '+(disable?'disabled':'')+'>'+esc(label)+'</button>';
const head=(name,description,action='')=>'<div class="page-heading"><div><h1>'+esc(name)+'</h1><p>'+esc(description)+'</p></div>'+action+'</div>';
const sect=(name,body,action='')=>'<section class="section"><div class="section-head"><h2>'+esc(name)+'</h2>'+action+'</div>'+body+'</section>';
const blank=t=>'<div class="empty">'+esc(t)+'</div>';
const num=a=>Number(a)||0;
const sum=(a,key)=>a.reduce((s,x)=>s+num(x[key]),0);
const metric=(name,value)=>'<div class="metric"><div class="metric-label">'+esc(name)+'</div><div class="metric-value">'+esc(value)+'</div></div>';
const badge=s=>'<span class="badge">'+esc(s||'не указано')+'</span>';
const record=(action,name,sub,right,tag='')=>'<button class="list-row" type="button" data-action="'+esc(action)+'"><div class="list-row-head"><span class="list-title">'+esc(name)+'</span><span class="row-money">'+esc(right)+'</span></div><div class="list-desc">'+esc(sub)+'</div>'+(tag?'<div class="row-meta">'+badge(tag)+'</div>':'')+'</button>';
const locked=()=>safe()?'':'<p class="notice" style="margin-top:15px">пока только просмотр. Google остаётся источником до переключения.</p>';
function stored(){try{return JSON.parse(sessionStorage.getItem('kadr-core-session')||'null')}catch{return null}}
function persist(){try{if(access&&refresh)sessionStorage.setItem('kadr-core-session',JSON.stringify({access,refresh}));else sessionStorage.removeItem('kadr-core-session')}catch{}}
async function renew(){if(!refresh)return false;try{const r=await fetch(API+'/auth/v1/token?grant_type=refresh_token',{method:'POST',headers:{apikey:KEY,'Content-Type':'application/json'},body:JSON.stringify({refresh_token:refresh}),cache:'no-store'});if(!r.ok)throw Error('refresh');const j=await r.json();access=j.access_token;refresh=j.refresh_token;persist();return true}catch{access=refresh=null;persist();return false}}
async function req(path,body,retry=true){const headers={apikey:KEY,'Content-Type':'application/json'};if(access)headers.Authorization='Bearer '+access;let r=await fetch(API+path,{method:'POST',headers,body:JSON.stringify(body||{}),cache:'no-store'});if(r.status===401&&retry&&await renew()){headers.Authorization='Bearer '+access;r=await fetch(API+path,{method:'POST',headers,body:JSON.stringify(body||{}),cache:'no-store'})}const j=await r.json().catch(()=>({}));if(!r.ok)throw Error(j.msg||j.message||j.error_description||j.error||'запрос отклонён');return j}
async function read(resource){let arr=[],after=null;for(let i=0;i<100;i++){const r=await req('/rest/v1/rpc/kadr_read',{resource,after_id:after,page_size:200});if(!Array.isArray(r))throw Error('неверный ответ сервера');arr.push(...r);if(r.length<200)return arr;after=String(r.at(-1).id)}throw Error('слишком длинный реестр')}
async function fetchRows(resource,force=false){if(force||!cache[resource])cache[resource]=await read(resource);return cache[resource]}
async function session(){user=await req('/rest/v1/rpc/kadr_session',{});return user}
async function signIn(email,password){const j=await req('/auth/v1/token?grant_type=password',{email,password},false);access=j.access_token;refresh=j.refresh_token;persist();await session()}
function showLogin(message=''){$('login').hidden=false;$('shell').hidden=true;$('login-message').textContent=message}
function shell(){
 $('login').hidden=true;$('shell').hidden=false;$('user-name').textContent=user.name+' · '+user.role;
 document.querySelectorAll('.navbtn').forEach(b=>{const selected=tab===b.dataset.tab;b.classList.toggle('active',selected);b.setAttribute('aria-current',selected?'page':'false')});
 $('management-grid').innerHTML=menus.map(x=>button(names[x],'manage:'+x)).join('');
}
function toggleMenu(force){let open=force===undefined?$('management').hidden:force;$('management').hidden=!open;$('management-toggle').setAttribute('aria-expanded',String(open))}
function navigate(dest){tab=dest;manage=null;detail=null;filter='';toggleMenu(false);shell();load()}
function needed(){
 if(detail?.kind==='order')return ['order_cards','order_items','tasks','activities'];
 if(detail?.kind==='client')return ['client_cards','order_cards','tasks','activities'];
 if(tab==='today')return ['today_actions','order_cards','payments'];
 if(tab==='orders')return ['order_cards'];
 if(tab==='calendar')return ['today_actions','tasks'];
 if(tab==='clients')return ['client_cards'];
 if(tab==='finance')return ['order_cards','payments','expenses'];
 return [manage||'stock'];
}
async function load(force=false){const n=++seq;$('status').textContent='загрузка…';try{await Promise.all(needed().map(x=>fetchRows(x,force)));if(n!==seq)return;$('status').textContent='';render()}catch(e){if(n!==seq)return;$('status').textContent='';$('content').innerHTML='<div class="card error" role="alert">'+esc(e.message)+'</div>'+button('повторить','reload')}}
function render(){shell();if(detail?.kind==='order')return renderOrder();if(detail?.kind==='client')return renderClient();if(tab==='today')return renderToday();if(tab==='orders')return renderOrders();if(tab==='calendar')return renderCalendar();if(tab==='clients')return renderClients();if(tab==='finance')return renderFinance();renderManagement()}
function renderToday(){
 const actions=cache.today_actions||[],orders=cache.order_cards||[],payments=cache.payments||[],now=today();
 const group=fn=>actions.filter(fn).sort((a,b)=>new Date(a.due_at)-new Date(b.due_at));
 const draw=a=>record('event:'+a.id,a.title||a.kind,dtime(a.due_at)+' · '+a.kind,'',a.status);
 const pending=orders.filter(x=>['Уточняем','Ждём ответа'].includes(x.status));
 $('content').innerHTML=head('сегодня',dtime(now+'T12:00:00+04:00'))+
 '<div class="grid three">'+metric('получено сегодня',gel(sum(payments.filter(x=>x.effective_date===now),'received')))+metric('в работе',orders.filter(x=>x.status==='В работе').length)+metric('ожидают ответа',pending.length)+'</div>'+
 sect('просрочено',group(x=>iso(x.due_at)<now).length?'<div class="list">'+group(x=>iso(x.due_at)<now).map(draw).join('')+'</div>':blank('подтверждённых просроченных действий нет'))+
 sect('на сегодня',group(x=>iso(x.due_at)===now).length?'<div class="list">'+group(x=>iso(x.due_at)===now).map(draw).join('')+'</div>':blank('задач с подтверждённым сроком на сегодня нет'))+
 sect('ожидают ответа',pending.length?'<div class="list">'+pending.map(x=>record('order:'+x.id,x.client_name||x.id,x.id+' · '+(x.product||''),'',x.status)).join('')+'</div>':blank('нет обращений в ожидании'))+locked();
}
function renderOrders(){
 const a=(cache.order_cards||[]).filter(x=>(!filter||String([x.id,x.client_name,x.product].join(' ')).toLowerCase().includes(filter.toLowerCase())));
 $('content').innerHTML=head('заказы',(cache.order_cards||[]).length+' обращений',button('+ обращение','form:create_order',true,!safe()))+
 '<div class="searchbox"><input id="search" type="search" value="'+esc(filter)+'" placeholder="имя, ID или продукт" aria-label="поиск заказов"></div>'+
 (a.length?'<div class="list">'+a.map(x=>record('order:'+x.id,x.client_name||x.id,x.id+' · '+(x.product||'не указан продукт'),x.agreed_amount==null?'':gel(x.agreed_amount),x.status)).join('')+'</div>':blank('заказов по запросу нет'))+locked();
 bindSearch(renderOrders);
}
function renderClients(){
 const a=(cache.client_cards||[]).filter(x=>!filter||String([x.name,x.contact].join(' ')).toLowerCase().includes(filter.toLowerCase()));
 $('content').innerHTML=head('клиенты',(cache.client_cards||[]).length+' контактов',button('+ клиент','form:create_client',true,!safe()))+
 '<div class="searchbox"><input id="search" type="search" value="'+esc(filter)+'" placeholder="имя или контакт" aria-label="поиск клиентов"></div>'+
 (a.length?'<div class="list">'+a.map(x=>record('client:'+x.id,x.name,x.contact||'контакт не указан',x.orders_count+' заказов')).join('')+'</div>':blank('клиентов по запросу нет'))+locked();
 bindSearch(renderClients);
}
function bindSearch(fn){const el=$('search');el.oninput=()=>{filter=el.value;const pos=el.selectionStart;fn();$('search').focus();$('search').setSelectionRange(pos,pos)}}
function renderFinance(){
 const orders=cache.order_cards||[],payments=cache.payments||[],expenses=cache.expenses||[];
 const due=orders.filter(x=>num(x.outstanding_amount)>0);
 const verified=orders.filter(x=>x.verified_profit!=null);
 const paidCosts=expenses.filter(x=>x.fact_type==='факт'&&x.money_movement==='оплачено');
 $('content').innerHTML=head('финансы','только подтверждённые операции',button('+ расход','form:record_expense',true,!safe()))+
 '<div class="grid two">'+metric('все поступления',gel(sum(payments,'received')))+metric('долги клиентов',gel(sum(due,'outstanding_amount')))+metric('чаевые',gel(sum(payments,'tips')))+metric('оплаченные расходы',gel(sum(paidCosts,'amount')))+'</div>'+
 sect('фактическая прибыль','<div class="card"><div class="metric-value">'+(verified.length?esc(gel(sum(verified,'verified_profit'))):'не подтверждена')+'</div><p class="subtle">подтверждена по '+verified.length+' из '+orders.filter(x=>x.agreed_amount!=null).length+' согласованных заказов. закупки материалов не равны их себестоимости.</p></div>')+
 sect('долги',due.length?'<div class="list">'+due.map(x=>record('order:'+x.id,x.client_name||x.id,x.id+' · '+(x.product||''),gel(x.outstanding_amount))).join('')+'</div>':blank('неоплаченных остатков нет'))+
 sect('последние поступления',payments.length?'<div class="list">'+[...payments].sort((a,b)=>String(b.effective_date).localeCompare(String(a.effective_date))||String(b.id).localeCompare(String(a.id))).slice(0,10).map(x=>record('order:'+x.order_id,x.order_id,String(x.effective_date),gel(x.received))).join('')+'</div>':blank('платежей нет'))+
 '<div class="sheet-actions">'+button('записать платёж','form:record_payment',true,!safe())+button('все платежи','manage:payments')+button('все расходы','manage:expenses')+'</div>'+locked();
}

})();