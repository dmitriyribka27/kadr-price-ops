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

const GROUPS=[
 {title:'производство и материалы',hint:'изготовление, остатки и движение бумаги',items:['production','stock','inventory','receipts','writeoffs','materials']},
 {title:'деньги и услуги',hint:'операции и актуальные позиции прайса',items:['payments','expenses','catalog','order_items']},
 {title:'работа с клиентами',hint:'дизайн, задачи и подтверждённые контакты',items:['design','tasks','activities']},
 {title:'контент и решения',hint:'публикации, статистика и принятые правила',items:['content','content_metrics','decisions']}
];
const RCONFIG={
 production:{label:'партия',title:r=>r.order_id||r.id,subtitle:r=>r.id+' · '+r.sku,meta:r=>r.good_sheets+' годных · '+r.waste_sheets+' брак',status:'status',search:['id','order_id','sku','note','status'],filters:['status','sku'],sort:'id'},
 stock:{label:'материал',title:r=>r.name||r.id,subtitle:r=>r.id+' · '+(r.unit||''),meta:r=>r.balance==null?'остаток не подтверждён':r.balance+' '+(r.unit||''),status:'control',search:['id','name','control'],filters:['control'],sort:'id'},
 inventory:{label:'подсчёт',title:r=>r.sku,subtitle:r=>r.counted_on||'',meta:r=>r.quantity+' шт.',search:['id','sku','evidence','counted_on'],filters:['sku'],sort:'counted_on'},
 catalog:{label:'позиция',title:r=>r.name,subtitle:r=>r.id+' · '+r.category,meta:r=>r.price_model, status:'status',search:['id','name','category','description'],filters:['category','status'],sort:'name'},
 materials:{label:'упаковка',title:r=>r.name,subtitle:r=>r.id+' · '+r.format,meta:r=>r.pack_price==null?'':gel(r.pack_price),status:'status',search:['id','name','format','status'],filters:['format','status'],sort:'name'},
 receipts:{label:'приход',title:r=>r.sku,subtitle:r=>r.id+' · '+r.received_on,meta:r=>r.quantity+' шт.',search:['id','sku','received_on'],filters:['sku'],sort:'received_on'},
 writeoffs:{label:'списание',title:r=>r.sku,subtitle:r=>r.id+' · '+(r.order_id||'без заказа'),meta:r=>r.quantity+' шт.',search:['id','sku','reason','order_id'],filters:['sku'],sort:'effective_date'},
 expenses:{label:'расход',title:r=>r.category,subtitle:r=>r.id+' · '+r.effective_date,meta:r=>gel(r.amount),status:'fact_type',search:['id','category','order_id','note'],filters:['fact_type','accounting_kind'],sort:'effective_date'},
 payments:{label:'платёж',title:r=>r.order_id,subtitle:r=>r.id+' · '+r.effective_date,meta:r=>gel(r.amount),status:'payment_type',search:['id','order_id','method','external_id'],filters:['payment_type','method'],sort:'effective_date'},
 design:{label:'дизайн',title:r=>r.title,subtitle:r=>r.id+' · '+(r.order_id||'без заказа'),meta:r=>r.deadline?dtime(r.deadline):'',status:'status',search:['id','title','order_id','status'],filters:['status','assignee'],sort:'deadline'},
 tasks:{label:'задача',title:r=>r.title,subtitle:r=>r.order_id||'задача студии',meta:r=>dtime(r.due_at),status:'status',search:['title','order_id','assignee','status'],filters:['status','assignee'],sort:'due_at'},
 activities:{label:'контакт',title:r=>r.summary,subtitle:r=>r.order_id||r.client_id,meta:r=>dtime(r.happened_at),status:'channel',search:['summary','order_id','channel','kind'],filters:['channel','kind'],sort:'happened_at'},
 content:{label:'публикация',title:r=>r.topic,subtitle:r=>r.id+' · '+r.platform,meta:r=>r.effective_date||'',status:'status',search:['id','topic','platform','status'],filters:['status','platform'],sort:'effective_date'},
 content_metrics:{label:'замер',title:r=>r.content_id,subtitle:r=>r.measured_on,meta:r=>r.views==null?'':r.views+' просмотров',search:['content_id','measured_on','source'],filters:['content_id'],sort:'measured_on'},
 decisions:{label:'решение',title:r=>r.decision,subtitle:r=>r.id+' · '+r.area,meta:r=>r.effective_date||'',status:'status',search:['id','decision','area','status'],filters:['area','status'],sort:'effective_date'},
 order_items:{label:'позиция заказа',title:r=>r.description,subtitle:r=>r.order_id+' · '+(r.sku||'услуга'),meta:r=>r.quantity+' '+(r.unit||''),search:['order_id','sku','description'],filters:['sku'],sort:'order_id'}
};
let managementFilter='all',managementSort='newest',managementPage=1,orderStatus='all',orderSort='recent',clientSort='name',financePeriod='all';
function clearManagementFilters(){managementFilter='all';managementSort='newest';managementPage=1}
function filteredAndSorted(arr,resource,query='',choice='all',sort='newest'){
 const cfg=RCONFIG[resource]||{},fields=cfg.search||['id'],target=query.trim().toLocaleLowerCase('ru-RU'),filterKey=cfg.filters?.[0];
 const filtered=arr.filter(r=>(!target||fields.some(k=>String(r[k]??'').toLocaleLowerCase('ru-RU').includes(target)))&&(choice==='all'||String(r[filterKey]??'')===choice));
 const key=cfg.sort||'id';
 return filtered.sort((a,b)=>{
  const va=a[key],vb=b[key];
  if(sort==='name')return String(cfg.title?.(a)||a.id).localeCompare(String(cfg.title?.(b)||b.id),'ru');
  if(sort==='oldest')return String(va??'').localeCompare(String(vb??''),'ru');
  return String(vb??'').localeCompare(String(va??''),'ru');
 })
}
function choiceSelect(id,label,options,current){
 return '<label class="control-label" for="'+id+'">'+esc(label)+'</label><select id="'+id+'" class="control-select" aria-label="'+esc(label)+'">'+options.map(([value,title])=>'<option value="'+esc(value)+'" '+(String(current)===String(value)?'selected':'')+'>'+esc(title)+'</option>').join('')+'</select>'
}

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
 $('management-grid').innerHTML=GROUPS.map(g=>'<section class="mg-group"><div class="mg-title">'+esc(g.title)+'</div><p class="mg-caption">'+esc(g.hint)+'</p><div class="mg-links">'+g.items.map(x=>'<button class="mg-link" type="button" data-action="manage:'+x+'"><span>'+esc(names[x])+'</span><span aria-hidden="true">›</span></button>').join('')+'</div></section>').join('');
}
function toggleMenu(force){let open=force===undefined?$('management').hidden:force;$('management').hidden=!open;$('management-toggle').setAttribute('aria-expanded',String(open))}
function navigate(dest){tab=dest;manage=null;detail=null;filter='';clearManagementFilters();toggleMenu(false);shell();load()}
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
 const awaiting=orders.filter(x=>x.status==='Ждём ответа');
 const clarifying=orders.filter(x=>x.status==='Уточняем');
 const overdue=group(x=>iso(x.due_at)<now),due=group(x=>iso(x.due_at)===now);
 const pendingCards=pending.slice(0,5).map(x=>record('order:'+x.id,x.client_name||x.id,x.id+' · '+(x.product||''),'',x.status)).join('');
 $('content').innerHTML=head('сегодня',new Date().toLocaleDateString('ru-RU',{timeZone:'Asia/Tbilisi',day:'numeric',month:'long',year:'numeric'}))+
 '<div class="grid three">'+metric('получено сегодня',gel(sum(payments.filter(x=>x.effective_date===now),'received')))+metric('в работе',orders.filter(x=>x.status==='В работе').length)+metric('ждут ответа',awaiting.length)+'</div>'+
 (clarifying.length?'<p class="notice" style="margin-top:10px">на уточнении: '+clarifying.length+' обращений</p>':'')+
 (overdue.length||due.length?sect('сроки и задачи',
 (overdue.length?'<h3 class="mg-subheading">просрочено · '+overdue.length+'</h3><div class="list">'+overdue.map(draw).join('')+'</div>':'')+
 (due.length?'<h3 class="mg-subheading">на сегодня · '+due.length+'</h3><div class="list">'+due.map(draw).join('')+'</div>':'')
 ):'<div class="mg-quiet-notice">нет подтверждённых задач с датой на сегодня или просроченных сроков</div>')+
 sect('требуют ответа или уточнения',pending.length?'<div class="list">'+pendingCards+'</div>'+
 (pending.length>5?'<div class="sheet-actions">'+button('все '+pending.length+' обращений','back:orders')+'</div>':''):blank('нет обращений, ожидающих ответа или уточнения'))+locked();
}

const ORDER_STATUS_GROUPS=[
 ['all','все',()=>true],
 ['active','в работе',o=>['Согласована','Оплачена','В работе','Готова'].includes(o.status)],
 ['waiting','ожидание',o=>['Ждём ответа','Уточняем','Расчёт отправлен'].includes(o.status)],
 ['new','новые',o=>o.status==='Новая'],
 ['done','выданы',o=>o.status==='Выдана'],
 ['closed','закрыты',o=>['Закрыта без заказа','Отложено'].includes(o.status)]
];
function orderResults(all){
 const group=ORDER_STATUS_GROUPS.find(g=>g[0]===orderStatus)||ORDER_STATUS_GROUPS[0];
 const query=filter.toLocaleLowerCase('ru-RU');
 const rows=all.filter(x=>(!query||String([x.id,x.client_name,x.client_contact,x.product,x.status].join(' ')).toLocaleLowerCase('ru-RU').includes(query))&&group[2](x));
 rows.sort((a,b)=>orderSort==='alphabet'?String(a.client_name||'').localeCompare(String(b.client_name||''),'ru'):
 orderSort==='amount'?num(b.agreed_amount)-num(a.agreed_amount):
 String(orderSort==='oldest'?a.id:b.id).localeCompare(String(orderSort==='oldest'?b.id:a.id),'ru'));
 return {count:rows.length,html:rows.length?'<div class="list">'+rows.map(x=>record('order:'+x.id,x.client_name||x.id,
 x.id+' · '+(x.product||'не указан продукт'),x.agreed_amount==null?'':gel(x.agreed_amount),x.status)).join('')+'</div>':blank('по выбранным условиям заказов нет')};
}
function renderOrders(){
 const all=cache.order_cards||[],res=orderResults(all);
 const statuses='<div class="chips order-filters" aria-label="фильтр заказов">'+ORDER_STATUS_GROUPS.map(g=>
 '<button class="chip '+(orderStatus===g[0]?'active':'')+'" type="button" data-action="order-filter:'+g[0]+'">'+esc(g[1])+
 ' <span class="filter-count">'+all.filter(g[2]).length+'</span></button>').join('')+'</div>';
 $('content').innerHTML=head('заказы',all.length+' обращений',button('+ обращение','form:create_order',true,!safe()))+
 '<div class="mg-toolbar orders-toolbar"><div class="mg-search"><label class="control-label" for="search">найти заказ</label>'+
 '<input id="search" type="search" value="'+esc(filter)+'" placeholder="клиент, номер, изделие…" autocomplete="off"></div>'+
 statuses+'<div class="order-tools"><span id="order-result-count">показано '+res.count+' из '+all.length+'</span>'+
 choiceSelect('orders-sort','порядок',[['recent','новые'],['oldest','старые'],['alphabet','по клиенту'],['amount','по сумме']],orderSort)+'</div></div>'+
 '<div id="order-result-list">'+res.html+'</div>'+locked();
 $('search').oninput=()=>{filter=$('search').value;const r=orderResults(all);$('order-result-count').textContent='показано '+r.count+' из '+all.length;$('order-result-list').innerHTML=r.html};
 const sort=$('orders-sort');if(sort)sort.onchange=()=>{orderSort=sort.value;renderOrders()};
}
function orderWord(n){const k=n%100;if(k>=11&&k<=14)return 'заказов';const m=k%10;return m===1?'заказ':m>=2&&m<=4?'заказа':'заказов'}
function clientResults(all){
 const query=filter.toLocaleLowerCase('ru-RU');
 const rows=all.filter(x=>!query||String([x.name,x.contact,x.channel].join(' ')).toLocaleLowerCase('ru-RU').includes(query));
 rows.sort((x,y)=>clientSort==='orders'?num(y.orders_count)-num(x.orders_count)||String(x.name).localeCompare(String(y.name),'ru'):
 clientSort==='recent'?String(y.last_contact_at||'').localeCompare(String(x.last_contact_at||'')):String(x.name||'').localeCompare(String(y.name||''),'ru'));
 return {count:rows.length,html:rows.length?'<div class="list">'+rows.map(x=>record('client:'+x.id,x.name,
 x.contact||'контакт не указан',x.orders_count+' '+orderWord(num(x.orders_count)))).join('')+'</div>':blank('клиентов по запросу нет')};
}
function renderClients(){
 const all=cache.client_cards||[],res=clientResults(all);
 $('content').innerHTML=head('клиенты',all.length+' контактов',button('+ клиент','form:create_client',true,!safe()))+
 '<div class="mg-toolbar"><div class="mg-search"><label class="control-label" for="search">найти клиента</label>'+
 '<input id="search" type="search" value="'+esc(filter)+'" placeholder="имя, проект или контакт"></div>'+
 '<div class="order-tools"><span id="client-result-count">показано '+res.count+'</span>'+
 choiceSelect('client-sort','сортировка',[['name','по имени'],['orders','по числу заказов'],['recent','по последнему общению']],clientSort)+'</div></div>'+
 '<div id="client-result-list">'+res.html+'</div>'+locked();
 $('search').oninput=()=>{filter=$('search').value;const r=clientResults(all);$('client-result-count').textContent='показано '+r.count;$('client-result-list').innerHTML=r.html};
 const sort=$('client-sort');if(sort)sort.onchange=()=>{clientSort=sort.value;renderClients()};
}
function financeFrom(period){
 const local=today(),base=new Date(local+'T12:00:00Z');
 if(period==='all')return null;
 if(period==='today')return local;
 if(period==='month')return local.slice(0,7)+'-01';
 base.setUTCDate(base.getUTCDate()-(period==='week'?6:29));
 return base.toISOString().slice(0,10);
}
function renderFinance(){
 const orders=cache.order_cards||[],payments=cache.payments||[],expenses=cache.expenses||[];
 const start=financeFrom(financePeriod),within=date=>!start||String(date||'')>=start;
 const periodPayments=payments.filter(x=>within(x.effective_date)),periodExpenses=expenses.filter(x=>within(x.effective_date));
 const due=orders.filter(x=>num(x.outstanding_amount)>0);
 const verified=orders.filter(x=>x.verified_profit!=null);
 const paidCosts=periodExpenses.filter(x=>x.fact_type==='факт'&&x.money_movement==='оплачено');
 const options=[['today','сегодня'],['week','7 дней'],['month','этот месяц'],['all','всё время']];
 const caption=financePeriod==='all'?'за всё время':'за выбранный период';
 const filters='<div class="chips finance-filters" aria-label="период финансов">'+options.map(([k,t])=>'<button type="button" class="chip '+(financePeriod===k?'active':'')+'" data-action="finance-period:'+k+'">'+t+'</button>').join('')+'</div>';
 $('content').innerHTML=head('финансы','подтверждённые операции и обязательства',button('+ расход','form:record_expense',true,!safe()))+
 filters+
 '<div class="grid two">'+metric('поступления '+caption,gel(sum(periodPayments,'received')))+metric('долг сейчас',gel(sum(due,'outstanding_amount')))+
 metric('чаевые '+caption,gel(sum(periodPayments,'tips')))+metric('оплаченные расходы '+caption,gel(sum(paidCosts,'amount')))+'</div>'+
 sect('прибыль по завершённым расчётам','<div class="card"><div class="metric-value">'+(verified.length?esc(gel(sum(verified,'verified_profit'))):'не подтверждена')+
 '</div><p class="subtle">за всё время: подтверждено по '+verified.length+' из '+orders.filter(x=>x.agreed_amount!=null).length+
 ' согласованных заказов. закупка материалов не равна себестоимости заказа.</p></div>')+
 sect('непогашенные суммы',due.length?'<div class="list">'+due.map(x=>record('order:'+x.id,x.client_name||x.id,x.id+' · '+(x.product||''),gel(x.outstanding_amount))).join('')+'</div>':blank('неоплаченных остатков нет'))+
 sect('поступления '+caption,periodPayments.length?'<div class="mg-record-list">'+[...periodPayments].sort((a,b)=>
 String(b.effective_date).localeCompare(String(a.effective_date))||String(b.id).localeCompare(String(a.id))).slice(0,20).map(x=>
 '<button class="mg-record" type="button" data-action="order:'+esc(x.order_id)+'"><span class="mg-record-main"><strong>'+esc(x.order_id)+'</strong><small>'+esc(x.effective_date||'дата не указана')+
 (num(x.tips)?' · чаевые '+esc(gel(x.tips)):'')+'</small></span><span class="mg-record-aside"><b>'+esc(gel(x.received))+'</b></span></button>').join('')+'</div>':
 blank('за выбранный период поступлений нет'))+
 '<div class="sheet-actions">'+button('записать платёж','form:record_payment',true,!safe())+button('реестр платежей','manage:payments')+button('реестр расходов','manage:expenses')+'</div>'+locked();
}

function value(k,v){return '<div class="value-row"><span>'+esc(k)+'</span><span>'+esc(v==null?'не указано':v)+'</span></div>'}
function renderOrder(){
 const o=(cache.order_cards||[]).find(x=>x.id===detail.id);if(!o){detail=null;return renderOrders()}
 const lines=(cache.order_items||[]).filter(x=>x.order_id===o.id).sort((a,b)=>a.line_no-b.line_no);
 const tasks=(cache.tasks||[]).filter(x=>x.order_id===o.id);
 const activities=(cache.activities||[]).filter(x=>x.order_id===o.id);
 const lockedComposition=o.agreed_amount!=null||!['Новая','Уточняем','Расчёт отправлен','Ждём ответа','Отложено'].includes(o.status)||num(o.received_amount)>0;
 $('content').innerHTML=button('← заказы','back:orders')+
 '<div class="detail-head" style="margin-top:16px"><h1>заказ '+esc(o.id)+'</h1>'+badge(o.status)+'<p class="subtle">'+esc(o.product||'не указан')+'</p></div>'+
 sect('клиент','<div class="card"><h2>'+esc(o.client_name||'не указан')+'</h2>'+button('карточка','client:'+o.client_id)+'</div>')+
 sect('состав заказа','<div class="card">'+(lines.length?lines.map(i=>value(i.description+' · '+i.quantity+' '+(i.unit||''),gel(i.unit_price))).join(''):blank('детальный состав не заполнен'))+
 (o.parameters?'<p class="subtle">'+esc(o.parameters)+'</p>':'')+
 (!lockedComposition?button('изменить состав','compose:'+o.id,false,!safe()):'')+'</div>')+
 (o.design_summary?sect('дизайн','<div class="card">'+value('этап',o.design_summary.status)+value('задача',o.design_summary.title)+'</div>'):'')+
 sect('деньги','<div class="card">'+value('согласовано',gel(o.agreed_amount))+value('получено',gel(o.received_amount))+value('чаевые',gel(o.tips))+value('осталось',gel(o.outstanding_amount))+
 '<div class="sheet-actions">'+button('добавить платёж','form:record_payment:'+o.id,true,!safe())+
 (lockedComposition?'':button('согласовать цену','form:agree_order_price:'+o.id,false,!safe()))+'</div></div>')+
 sect('сроки','<div class="card">'+value('следующее действие',o.next_action)+value('срок',dtime(o.next_action_at))+
 value('производство',dtime(o.production_deadline))+value('выдача',dtime(o.delivery_at))+
 '<div class="sheet-actions">'+button('редактировать','form:update_order:'+o.id,false,!safe())+button('статус','form:change_order_status:'+o.id,false,!safe())+'</div></div>')+
 sect('задачи',tasks.length?'<div class="list">'+tasks.map(x=>record('task:'+x.id,x.title,dtime(x.due_at),'',x.status)).join('')+'</div>':blank('нет подтверждённых задач'))+
 sect('история общения',activities.length?'<div class="card">'+activities.map(x=>value(dtime(x.happened_at)+' · '+x.channel,x.summary)).join('')+'</div>':blank('нет подтверждённых сообщений'))+
 '<div class="sheet-actions">'+button('новая задача','form:create_task:'+o.id,false,!safe())+
 button('добавить факт общения','form:record_client_activity:'+o.id,false,!safe())+'</div>'+locked();
}
function renderClient(){
 const c=(cache.client_cards||[]).find(x=>String(x.id)===detail.id);if(!c){detail=null;return renderClients()}
 const orders=(cache.order_cards||[]).filter(x=>x.client_id===c.id);
 const acts=(cache.activities||[]).filter(x=>x.client_id===c.id).sort((a,b)=>new Date(b.happened_at)-new Date(a.happened_at));
 const tasks=(cache.tasks||[]).filter(x=>x.client_id===c.id);
 $('content').innerHTML=button('← клиенты','back:clients')+
 '<div class="detail-head" style="margin-top:16px"><h1>'+esc(c.name)+'</h1><p class="subtle">'+esc(c.channel||'канал не указан')+'</p></div>'+
 sect('контакт','<div class="card">'+value('связаться',c.contact||'нет контакта')+'</div>')+
 sect('заказы',orders.length?'<div class="list">'+orders.map(x=>record('order:'+x.id,x.product||x.id,x.id,gel(x.agreed_amount),x.status)).join('')+'</div>':blank('заказов пока нет'))+
 sect('задачи',tasks.length?'<div class="list">'+tasks.map(x=>record('task:'+x.id,x.title,dtime(x.due_at),'',x.status)).join('')+'</div>':blank('задач пока нет'))+
 sect('история общения',acts.length?'<div class="card">'+acts.map(x=>value(dtime(x.happened_at)+' · '+x.channel,x.summary)).join('')+'</div>':blank('история пока не заполнена'))+
 '<div class="sheet-actions">'+button('создать заказ','form:create_order:client:'+c.id,true,!safe())+
 button('записать общение','form:record_client_activity:client:'+c.id,false,!safe())+
 button('создать задачу','form:create_task:client:'+c.id,false,!safe())+'</div>'+locked();
}
function renderCalendar(){
 const a=cache.today_actions||[],yr=month.getUTCFullYear(),mo=month.getUTCMonth();
 const len=new Date(Date.UTC(yr,mo+1,0)).getUTCDate(),first=(new Date(Date.UTC(yr,mo,1)).getUTCDay()+6)%7;
 let grid=['пн','вт','ср','чт','пт','сб','вс'].map(x=>'<span class="weekday">'+x+'</span>').join('');
 for(let i=0;i<first;i++)grid+='<span></span>';
 for(let i=1;i<=len;i++){
 const key=yr+'-'+String(mo+1).padStart(2,'0')+'-'+String(i).padStart(2,'0');
 const mark=a.some(x=>iso(x.due_at)===key);
 grid+='<button type="button" class="day '+(chosen===key?'chosen':'')+'" data-action="date:'+key+'">'+i+(mark?'<span class="dot"></span>':'<span style="height:5px"></span>')+'</button>';
 }
 const selected=a.filter(x=>iso(x.due_at)===chosen);
 const ahead=a.filter(x=>iso(x.due_at)>=today()).sort((x,y)=>new Date(x.due_at)-new Date(y.due_at)).slice(0,8);
 const viewEvent=x=>record('event:'+x.id,x.title||x.kind,dtime(x.due_at)+' · '+x.kind,'',x.status);
 $('content').innerHTML=head('календарь','только реальные даты',button('+ задача','form:create_task',true,!safe()))+
 '<div class="card"><div class="calendar-bar">'+button('‹','month:-1')+'<span class="calendar-title">'+
 esc(new Date(Date.UTC(yr,mo,15)).toLocaleDateString('ru-RU',{timeZone:'UTC',month:'long',year:'numeric'}))+
 '</span>'+button('›','month:1')+'</div><div class="calendar-grid">'+grid+'</div></div>'+
 (selected.length?sect('выбранный день','<div class="list">'+selected.map(viewEvent).join('')+'</div>'):'')+
 (ahead.length?sect('ближайшие события','<div class="list">'+ahead.map(viewEvent).join('')+'</div>'):
 '<div class="mg-quiet-notice">подтверждённых сроков пока нет. когда появятся задачи или даты выдачи, они будут здесь.</div>')+locked();
}

function managementResult(data,source,cfg){
 const filtered=filteredAndSorted(data,source,filter,managementFilter,managementSort);
 const perPage=30,max=Math.max(1,Math.ceil(filtered.length/perPage)),page=Math.min(managementPage,max);
 managementPage=page;
 const shown=filtered.slice((page-1)*perPage,page*perPage);
 const rows=shown.map(x=>'<button class="mg-record" type="button" data-action="generic:'+source+':'+esc(x.id)+'"><span class="mg-record-main"><strong>'+
 esc(cfg.title?.(x)||x.name||x.id)+'</strong><small>'+esc(cfg.subtitle?.(x)||x.id)+
 '</small></span><span class="mg-record-aside">'+(cfg.meta?.(x)?'<b>'+esc(cfg.meta(x))+'</b>':'')+
 (cfg.status&&x[cfg.status]?'<em>'+esc(x[cfg.status])+'</em>':'')+'</span></button>').join('');
 return {count:filtered.length,html:(shown.length?'<div class="mg-record-list">'+rows+'</div>':blank('нет записей с выбранными параметрами'))+
 (filtered.length>perPage?'<div class="mg-pagination">'+button('назад','mg-page:-1',false,page===1)+
 '<span>'+page+' / '+max+'</span>'+button('далее','mg-page:1',false,page===max)+'</div>':'')};
}
function renderManagement(){
 const source=manage||'stock',data=cache[source]||[],cfg=RCONFIG[source]||{};
 const facet=cfg.filters?.[0],res=managementResult(data,source,cfg);
 const options=facet?[...new Set(data.map(r=>String(r[facet]??'')).filter(Boolean))].sort((a,b)=>a.localeCompare(b,'ru')):[];
 const sorting=[['newest','сначала новые'],['oldest','сначала старые'],['name','по названию']];
 $('content').innerHTML='<div class="mg-breadcrumb">'+button('← управление','openMenu')+'<span> / '+esc(names[source]||source)+'</span></div>'+
 head(names[source]||source,data.length+' записей в реестре',creates[source]?button('+ '+(cfg.label||'запись'),'form:'+creates[source],true,!safe()):'')+
 '<div class="mg-toolbar"><div class="mg-search"><label class="control-label" for="search">поиск по реестру</label>'+
 '<input id="search" type="search" value="'+esc(filter)+'" placeholder="название, ID, заказ…" autocomplete="off"></div>'+
 '<div class="mg-filter-row">'+(facet?'<div class="mg-control">'+
 choiceSelect('mg-filter',facet==='status'?'статус':facet==='sku'?'материал':facet==='control'?'проверка':facet==='category'?'категория':facet,
 [['all','все'],...options.map(v=>[v,v])],managementFilter)+'</div>':'')+
 '<div class="mg-control">'+choiceSelect('mg-sort','сортировка',sorting,managementSort)+'</div></div>'+
 '<div class="mg-results"><span id="mg-count">найдено: '+res.count+' из '+data.length+'</span>'+
 '<span id="mg-reset">'+(filter||managementFilter!=='all'?button('сбросить','clearMgmt'):'')+'</span></div></div>'+
 '<div id="mg-list-region">'+res.html+'</div>'+locked();
 const searchBox=$('search');
 searchBox.oninput=()=>{
  filter=searchBox.value;
  managementPage=1;
  const next=managementResult(data,source,cfg);
  $('mg-list-region').innerHTML=next.html;
  $('mg-count').textContent='найдено: '+next.count+' из '+data.length;
  $('mg-reset').innerHTML=filter||managementFilter!=='all'?button('сбросить','clearMgmt'):'';
 };
 const selector=$('mg-filter');if(selector)selector.onchange=()=>{managementFilter=selector.value;managementPage=1;renderManagement()};
 const sorter=$('mg-sort');if(sorter)sorter.onchange=()=>{managementSort=sorter.value;managementPage=1;renderManagement()};
}
const FIELD_LABELS={
 id:'ID',order_id:'заказ',client_id:'клиент',sku:'материал',name:'название',title:'название',summary:'содержание',
 status:'статус',control:'проверка',category:'категория',quantity:'количество',unit:'единица',
 amount:'сумма',tips:'чаевые',received:'поступило',price_model:'модель цены',pack_price:'цена упаковки',
 pack_quantity:'в упаковке',good_sheets:'годные листы',waste_sheets:'брак',printed_sides:'печатных сторон',
 unit_price:'цена за единицу',received_on:'дата прихода',effective_date:'дата операции',
 counted_on:'дата пересчёта',due_at:'срок',deadline:'срок',happened_at:'дата общения',
 material_rate:'ставка материала',ink_rate:'ставка чернил',method:'способ оплаты',platform:'площадка',
 topic:'тема',channel:'канал',kind:'тип',fact_type:'достоверность',accounting_kind:'тип учёта',
 money_movement:'движение денег',payment_type:'тип платежа',assignee:'ответственный',
 reason:'причина',note:'примечание',description:'описание',format:'формат',source:'источник',
 decision:'решение',area:'область',views:'просмотры',reactions:'реакции',comments:'комментарии',
 reposts:'репосты',leads:'обращения',revision:'версия записи',evidence:'подтверждение',
 recorded_at:'записано',created_at:'создано',updated_at:'изменено',price_snapshot:'снимок цены',
 density_gsm:'плотность, г/м²',balance:'остаток',received_total:'поступило'
};
const TECH_FIELDS=new Set(['request_key','external_id','actor_id','revision','created_at','recorded_at','updated_at','price_snapshot',
 'legacy_fact_link','rate_version','evidence','source','stock_consumption_mode','material_mode','reverses_id']);
function showValue(k,v){
 if(v===null||v===undefined||v==='')return 'нет данных';
 if(typeof v==='boolean')return v?'да':'нет';
 if(typeof v==='object')return JSON.stringify(v);
 if(['amount','tips','unit_price','pack_price','material_rate','ink_rate','cost'].includes(k))return gel(v);
 if(['due_at','deadline','happened_at','updated_at','created_at','recorded_at'].includes(k))return dtime(v);
 return String(v);
}
async function generic(resource,id){
 const x=(cache[resource]||[]).find(item=>String(item.id)===id);if(!x)return;
 const cfg=RCONFIG[resource]||{},title=cfg.title?.(x)||x.name||x.id;
 const actions={design:['update_design_task'],content:['update_content','record_content_metrics'],tasks:['update_task'],payments:['reverse_payment']};
 const primary=Object.entries(x).filter(([k])=>!TECH_FIELDS.has(k)&&k!=='id');
 const secondary=Object.entries(x).filter(([k])=>TECH_FIELDS.has(k));
 const rows=primary.map(([k,v])=>value(FIELD_LABELS[k]||k,showValue(k,v))).join('');
 const extra=secondary.length?'<details class="mg-details"><summary>технические данные и источник</summary>'+
 secondary.map(([k,v])=>value(FIELD_LABELS[k]||k,showValue(k,v))).join('')+'</details>':'';
 $('drawer-root').innerHTML='<div class="overlay"><aside class="drawer mg-drawer" role="dialog" aria-modal="true" aria-label="'+esc(names[resource]||resource)+'">'+
 '<div class="mg-detail-heading"><p class="overline">'+esc(names[resource]||resource)+' · '+esc(x.id)+'</p><h2>'+esc(title)+'</h2></div>'+
 '<div class="card mg-detail-card">'+rows+'</div>'+extra+
 '<div class="sheet-actions">'+(actions[resource]||[]).map(op=>button(names[op]||op,'form:'+op+':generic:'+resource+':'+id,false,!safe())).join('')+
 button('закрыть','closeDrawer')+'</div></aside></div>';
}
async function openForm(op,context={}){
 if(!window.KadrCoreForms)throw Error('формы CORE не загрузились');
 return window.KadrCoreForms.open(op,{who:user,context,read,
 send:(operation,request_id,payload)=>req('/rest/v1/rpc/kadr_command',{operation,request_id,payload}),
 onDone:async()=>{cache={};await session();await load(true)}});
}

function compose(id){
 const order=(cache.order_cards||[]).find(o=>o.id===id);if(!order)return;
 if(order.agreed_amount!=null){alert('для согласованного заказа нужна отдельная процедура изменения договорённости');return}
 const existing=(cache.order_items||[]).filter(x=>x.order_id===id).sort((a,b)=>a.line_no-b.line_no);
 const html='<div class="overlay"><aside class="drawer"><h2>состав '+esc(id)+'</h2><p class="subtle">состав чернового заказа. согласованную сумму эта форма не меняет.</p>'+
 '<form id="composition" class="stack"><div id="composition-lines"></div>'+
 button('+ позиция','addLine')+
 '<label>основание правки<textarea name="evidence" required placeholder="согласование или источник"></textarea></label>'+
 '<p id="composition-message" class="notice" role="status">'+(safe()?'':'до перехода на Supabase запись отключена')+'</p>'+
 '<div class="row"><button class="button primary" type="submit" '+(!safe()?'disabled':'')+'>сохранить состав</button>'+
 button('закрыть','closeDrawer')+'</div></form></aside></div>';
 $('drawer-root').innerHTML=html;
 function addLine(item={}){
 const el=document.createElement('div');el.className='sheet-line';
 el.innerHTML='<label>SKU (если есть)<input name="sku" value="'+esc(item.sku||'')+'"></label>'+
 '<label>название / работа<input name="description" required value="'+esc(item.description||'')+'"></label>'+
 '<div class="sheet-line-grid"><label>количество<input name="quantity" type="number" min="0.001" step="0.001" required value="'+esc(item.quantity??1)+'"></label>'+
 '<label>единица<input name="unit" value="'+esc(item.unit||'шт')+'"></label></div>'+
 '<label>цена за единицу, ₾ (если известна)<input name="unit_price" type="number" min="0" step="0.01" value="'+esc(item.unit_price??'')+'"></label>'+
 '<label>примечание<input name="note" value="'+esc(item.note||'')+'"></label><button type="button" class="button secondary remove">удалить строку</button>';
 el.querySelector('button.remove').onclick=()=>el.remove();$('composition-lines').append(el);
 }
 (existing.length?existing:[{}]).forEach(addLine);
 $('composition').onsubmit=async event=>{
 event.preventDefault();if(!safe())return;
 const form=event.currentTarget,msg=$('composition-message');
 const items=[];
 try{
 for(const el of $('composition-lines').children){
 const v=x=>el.querySelector('[name="'+x+'"]').value.trim();
 const entry={description:v('description'),quantity:Number(v('quantity'))};
 if(!entry.description||!Number.isFinite(entry.quantity)||entry.quantity<=0)throw Error('название и количество обязательны');
 for(const name of ['sku','unit','note'])if(v(name))entry[name]=v(name);
 if(v('unit_price')!==''){const price=Number(v('unit_price'));if(!Number.isFinite(price)||price<0||price!==Math.round(price*100)/100)throw Error('цена должна быть в тетри');entry.unit_price=price}
 items.push(entry);
 }
 const payload={order_id:id,expected_revision:order.revision,items,evidence:form.elements.evidence.value.trim()};
 if(!payload.evidence)throw Error('нужно основание правки');
 if(!confirm('сохранить состав? это действие попадёт в журнал CORE.'))return;
 const submit=form.querySelector('[type=submit]');submit.disabled=true;msg.textContent='отправка…';
 const reqId=form.dataset.requestId||(form.dataset.requestId=crypto.randomUUID());
 try{await req('/rest/v1/rpc/kadr_command',{operation:'replace_order_items',request_id:reqId,payload})}
 catch(err){msg.textContent='сервер не подтвердил: '+err.message+'; при повторе ключ запроса сохранится';submit.disabled=false;return}
 $('drawer-root').textContent='';cache={};await session();await load(true);
 }catch(err){msg.textContent=err.message}
 };
 // This button is inside the drawer; preserve its handler by delegated action.
 window.KadrAddLine=addLine;
}
async function action(command){
 try{
 if(command==='reload')return load(true);
 if(command==='openMenu')return toggleMenu();
 if(command.startsWith('order-filter:')){orderStatus=command.slice(13);return renderOrders()}
 if(command.startsWith('finance-period:')){financePeriod=command.slice(15);return renderFinance()}
 if(command==='clearMgmt'){filter='';managementFilter='all';managementPage=1;return renderManagement()}
 if(command.startsWith('mg-page:')){managementPage=Math.max(1,managementPage+Number(command.slice(8)));return renderManagement()}
 if(command==='closeDrawer'){$('drawer-root').textContent='';return}
 if(command==='addLine')return window.KadrAddLine?.();
 if(command.startsWith('back:'))return navigate(command.slice(5));
 if(command.startsWith('order:')){detail={kind:'order',id:command.slice(6)};return load()}
 if(command.startsWith('client:')){detail={kind:'client',id:command.slice(7)};return load()}
 if(command.startsWith('manage:')){manage=command.slice(7);detail=null;tab='management';filter='';clearManagementFilters();toggleMenu(false);shell();return load()}
 if(command.startsWith('date:')){chosen=command.slice(5);return renderCalendar()}
 if(command.startsWith('month:')){month.setUTCMonth(month.getUTCMonth()+Number(command.slice(6)));return renderCalendar()}
 if(command.startsWith('compose:'))return compose(command.slice(8));
 if(command.startsWith('event:')){
 const evt=(cache.today_actions||[]).find(x=>x.id===command.slice(6));if(!evt)return;
 if(evt.entity==='заказ')return action('order:'+evt.source_id);
 if(evt.entity==='задача'){manage='tasks';tab='management';detail=null;await load();return generic('tasks',evt.source_id)}
 if(evt.entity==='дизайн'){manage='design';tab='management';detail=null;await load();return generic('design',evt.source_id)}
 }
 if(command.startsWith('generic:')){
 const s=command.slice(8),i=s.indexOf(':');return generic(s.slice(0,i),s.slice(i+1));
 }
 if(command.startsWith('form:')){
 const pieces=command.slice(5).split(':'),op=pieces[0],rest=pieces.slice(1).join(':');
 let ctx={};
 if(rest.startsWith('generic:')){
  const sub=rest.slice(8),i=sub.indexOf(':'),resource=sub.slice(0,i),id=sub.slice(i+1);
  ctx=(cache[resource]||[]).find(x=>String(x.id)===id)||{};
 }else if(rest.startsWith('client:'))ctx.client_id=rest.slice(7);
 else if(rest){
  if(op==='create_order')ctx.client_id=rest;
  else if(op==='record_payment')ctx.order_id=rest;
  else if(op==='create_task'||op==='record_client_activity'){
    ctx.order_id=rest;
    ctx.client_id=(cache.order_cards||[]).find(x=>x.id===rest)?.client_id;
  }else ctx=(cache.order_cards||[]).find(x=>x.id===rest)||{};
 }
 return openForm(op,ctx)
 }
 }catch(e){$('status').textContent=e.message;$('status').classList.add('error')}
}
async function logout(){
 try{await req('/auth/v1/logout',{})}catch{}
 access=refresh=user=null;persist();cache={};detail=null;seq++;$('drawer-root').textContent='';showLogin();
}
function initialize(){
 $('login-form').onsubmit=async e=>{
 e.preventDefault();const form=e.currentTarget,btn=form.querySelector('button');
 btn.disabled=true;$('login-message').textContent='проверяем доступ…';
 try{await signIn(form.elements.email.value.trim(),form.elements.password.value);cache={};shell();await load()}
 catch(err){showLogin(err.message)}finally{btn.disabled=false}
 };
 document.querySelectorAll('.navbtn').forEach(btn=>btn.onclick=()=>navigate(btn.dataset.tab));
 $('management-toggle').onclick=()=>toggleMenu();
 $('management-close').onclick=()=>toggleMenu(false);
 $('logout').onclick=logout;
 $('management-grid').onclick=e=>{const b=e.target.closest('[data-action]');if(b)action(b.dataset.action)};
 $('content').onclick=e=>{const b=e.target.closest('[data-action]');if(b)action(b.dataset.action)};
 $('drawer-root').onclick=e=>{
 if(e.target.classList.contains('overlay')){$('drawer-root').textContent='';return}
 const b=e.target.closest('[data-action]');if(b)action(b.dataset.action);
 };
}
async function start(){
 initialize();const s=stored();
 if(!s?.access||!s?.refresh)return showLogin();
 access=s.access;refresh=s.refresh;
 try{await session();shell();await load()}
 catch(err){if(await renew()){try{await session();shell();await load();return}catch{}}showLogin('потребуется повторный вход')}
}
start();

})();