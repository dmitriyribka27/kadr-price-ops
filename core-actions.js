/* KADR CORE 1.1 command forms. Browser carries only the public key; authority lives in authenticated RPC. */
'use strict';
window.KadrCoreForms=(function(){
const F=(name,title,type,required,options)=>({name,title,type:type||'text',required:!!required,options});
const S={
create_client:{title:'новый клиент',tab:'clients',fields:[F('name','имя / проект','text',true),F('contact','контакт'),F('channel','канал'),F('additional_contacts','дополнительные контакты')]},
create_order:{title:'новое обращение',tab:'orders',fields:[F('client_id','клиент','clients',true),F('product','продукт / запрос','text',true),F('parameters','параметры','textarea'),F('proposed_price','предложенная цена, ₾','money'),F('next_action','следующее действие'),F('assignee','ответственный')]},
update_order:{title:'изменить обращение',tab:'orders',fromRow:true,fields:[F('parameters','параметры','textarea'),F('next_action','следующее действие'),F('next_action_at','срок действия','datetime-local'),F('production_deadline','срок производства','datetime-local'),F('delivery_at','дата и время выдачи','datetime-local'),F('assignee','ответственный'),F('proposed_price','предложенная цена, ₾','money')]},
agree_order_price:{title:'согласовать цену',tab:'orders',fromRow:true,fields:[F('agreed_price','согласованная сумма, ₾','money',true),F('price_version','версия прайса'),F('evidence','подтверждение клиента / источник','textarea',true)]},
amend_order_price:{title:'согласованная корректировка цены',tab:'orders',fromRow:true,admin:true,fields:[F('agreed_price','новая согласованная сумма, ₾','money',true),F('evidence','подтверждение клиента','textarea',true)]},
change_order_status:{title:'изменить статус',tab:'orders',fromRow:true,fields:[F('status','новый статус','select',true,['Новая','Уточняем','Расчёт отправлен','Ждём ответа','Согласована','Оплачена','В работе','Готова','Выдана','Отложено','Закрыта без заказа']),F('evidence','основание','textarea',true)]},
record_payment:{title:'поступивший платёж',tab:'payments',fields:[F('order_id','заказ','orders',true),F('amount','получено, ₾','money',true),F('effective_date','дата поступления','date',true),F('method','способ','text'),F('evidence','подтверждение платежа','textarea',true),F('external_id','ID внешней операции'),F('note','примечание')]},
reverse_payment:{title:'сторно платежа',tab:'payments',fromRow:true,admin:true,fields:[F('effective_date','дата сторно','date',true),F('evidence','подтверждение возврата','textarea',true),F('external_id','ID внешней операции'),F('note','основание')]},
record_expense:{title:'расход или оценка',tab:'expenses',fields:[F('order_id','заказ (для прямых затрат)','orders'),F('effective_date','дата','date',true),F('category','категория','text',true),F('fact_type','факт или оценка','select',true,['факт','оценка']),F('amount','сумма, ₾','money',true),F('accounting_kind','вид учёта','select',true,['прямой расход','закупка / инструмент','общий расход']),F('money_movement','денежное движение','select',true,['оплачено','нет — потребление','не подтверждено']),F('evidence','основание','textarea',true),F('note','примечание')]},
record_receipt:{title:'приход материалов',tab:'receipts',fields:[F('sku','складской SKU','stock',true),F('received_on','дата получения','date',true),F('quantity','количество','quantity',true),F('cost','стоимость, ₾','money',true),F('expense_id','подтверждённый ID расхода','text',true),F('evidence','основание','textarea',true),F('note','примечание')]},
record_writeoff:{title:'списание материала',tab:'writeoffs',fields:[F('sku','складской SKU','stock',true),F('order_id','заказ','orders'),F('effective_date','дата списания','date',true),F('quantity','количество','quantity',true),F('unit_rate','фактическая ставка, ₾','quantity'),F('reason','причина','text',true),F('evidence','основание','textarea',true),F('note','примечание')]},
create_design_task:{title:'новая дизайн-задача',tab:'design',fields:[F('title','задача','text',true),F('order_id','связанный заказ','orders'),F('deadline','срок дизайна','datetime-local'),F('next_action_at','следующее действие','datetime-local'),F('assignee','ответственный'),F('details','бриф и детали','textarea')]},
update_design_task:{title:'изменить дизайн-задачу',tab:'design',fromRow:true,fields:[F('title','название','text',true),F('status','статус','select',true,['Новая','В работе','На согласовании','Завершено','Отложено','Отменено']),F('deadline','срок дизайна','datetime-local'),F('next_action_at','следующее действие','datetime-local'),F('assignee','ответственный'),F('details','бриф и детали','textarea'),F('evidence','основание изменения','textarea')]},
create_content:{title:'запланировать контент',tab:'content',fields:[F('platform','площадка','text',true),F('topic','тема','text',true),F('effective_date','плановая дата','date'),F('url','ссылка'),F('order_id','связанный заказ','orders'),F('note','заметка','textarea')]},
update_content:{title:'изменить запись контента',tab:'content',fromRow:true,fields:[F('platform','площадка','text',true),F('topic','тема','text',true),F('status','статус','select',true,['запланировано','готово','опубликовано','отложено','отменено']),F('effective_date','дата публикации или плановая','date'),F('url','ссылка'),F('note','заметка','textarea'),F('evidence','подтверждение статуса','textarea')]},
record_content_metrics:{title:'зафиксировать метрики',tab:'content_metrics',fromRow:true,fields:[F('measured_on','дата замера','date',true),F('views','просмотры','integer'),F('reactions','реакции','integer'),F('comments','комментарии','integer'),F('reposts','репосты','integer'),F('leads','обращения','integer'),F('source','источник метрик','textarea',true)]},
record_decision:{title:'зафиксировать решение команды',tab:'decisions',admin:true,fields:[F('effective_date','дата решения','date',true),F('area','область','text',true),F('decision','текст решения','textarea',true),F('source','подтверждение решения','textarea',true),F('note','примечание','textarea')]},
record_inventory_count:{title:'подтвердить физический остаток',tab:'inventory',admin:true,fields:[F('sku','складской SKU','stock',true),F('counted_on','дата фактического подсчёта','date',true),F('quantity','фактическое количество','quantity',true),F('evidence','подтверждение подсчёта','textarea',true),F('reason','причина повторного подсчёта (если уже считали сегодня)','textarea')]},
create_task:{title:'новая задача',tab:'tasks',fields:[F('title','что нужно сделать','text',true),F('due_at','срок задачи','datetime-local',true),F('client_id','клиент','clients'),F('order_id','заказ','orders'),F('assignee','ответственный'),F('note','примечание','textarea'),F('evidence','источник задачи','textarea',true)]},
update_task:{title:'изменить задачу',tab:'tasks',fromRow:true,fields:[F('title','задача','text',true),F('due_at','срок','datetime-local',true),F('status','этап','select',true,['открыта','в работе','выполнена','отменена']),F('assignee','ответственный'),F('note','примечание','textarea'),F('evidence','подтверждение смены этапа','textarea')]},
record_client_activity:{title:'записать факт общения',tab:'activities',fields:[F('client_id','клиент','clients',true),F('order_id','заказ (если связан)','orders'),F('happened_at','когда общались','datetime-local',true),F('channel','канал','select',true,['Telegram','WhatsApp','Instagram','Телефон','Email','Лично','Другое']),F('kind','тип','select',true,['входящее','исходящее','встреча','заметка']),F('summary','что обсуждали','textarea',true),F('evidence','источник','textarea',true)]},
record_production:{title:'производственная партия',tab:'production',fields:[F('order_id','заказ','orders',true),F('sku','складской SKU','stock',true),F('good_sheets','годные листы','integer',true),F('waste_sheets','брак, листы','integer'),F('printed_sides','отпечатанные стороны','integer',true),F('material_rate','ставка материала ₾/лист','quantity'),F('ink_rate','ставка чернил ₾/сторона','quantity'),F('rate_version','версия норматива','text',true),F('writeoff_ids','связанные ID списаний (через запятую)','text'),F('evidence','факт / источник','textarea',true),F('note','примечание')]}
};
function today(){return new Date().toLocaleDateString('sv-SE',{timeZone:'Asia/Tbilisi'})}
function inputElement(field,initial,referenceRows){
 let el;
 if(field.type==='textarea'){el=document.createElement('textarea');el.rows=3}
 else if(field.type==='select'||['clients','orders','stock'].includes(field.type)){
  el=document.createElement('select');
  const blank=document.createElement('option');blank.value='';blank.textContent='выбрать…';el.append(blank);
  if(field.type==='select')for(const x of field.options){const opt=document.createElement('option');opt.value=x;opt.textContent=x;el.append(opt)}
  else for(const r of referenceRows[field.type]||[]){
   const opt=document.createElement('option');opt.value=field.type==='clients'?r.id:r.id;
   opt.textContent=field.type==='clients'?(r.name||'клиент')+' · '+(r.contact||r.id):field.type==='orders'?r.id+' · '+(r.product||''):r.id+' · '+(r.name||'');el.append(opt)
  }
 }else{el=document.createElement('input');el.type=field.type==='money'||field.type==='quantity'||field.type==='integer'?'number':field.type;
  if(el.type==='number'){el.min='0';el.step=field.type==='money'?'0.01':field.type==='integer'?'1':'any'}}
 el.name=field.name;el.required=field.required;
 if(initial!==undefined&&initial!==null){if(field.type==='datetime-local'){const d=new Date(initial);if(Number.isFinite(d.valueOf()))el.value=new Date(d.getTime()+4*60*60*1000).toISOString().slice(0,16)}else el.value=String(initial)}
 else if(field.type==='date')el.value=today();
 return el
}
function value(field,el){
 const x=String(el.value||'').trim();
 if(!x){if(field.required)throw Error('заполни поле: '+field.title);return undefined}
 if(field.type==='money'||field.type==='quantity'||field.type==='integer'){
  const n=Number(x);
  if(!Number.isFinite(n)||n<0||(field.type==='money'&&Math.abs(Math.round(n*100)-n*100)>1e-7)||(field.type==='integer'&&!Number.isInteger(n)))throw Error('некорректное число: '+field.title);
  return n
 }
 if(field.name==='writeoff_ids')return x.split(',').map(y=>y.trim()).filter(Boolean);
 if(field.name==='details')return {note:x};
 if(field.type==='datetime-local'){const d=new Date(x+':00+04:00');if(!Number.isFinite(d.valueOf()))throw Error('некорректное время: '+field.title);return d.toISOString()}
 return x
}
async function open(name,opts){
 const spec=S[name];if(!spec)throw Error('неизвестная операция');
 const {who,context={},read,send,onDone}=opts;
 if(spec.admin&&who.role!=='admin')throw Error('операция разрешена только администратору');
 if(!['admin','operator'].includes(who.role))throw Error('недостаточно прав');
 if(spec.fromRow&&!context.id)throw Error('сначала выбери запись');
 const root=document.getElementById('drawer-root');root.textContent='';
 const overlay=document.createElement('div');overlay.className='overlay';overlay.id='form-overlay';
 const aside=document.createElement('aside');aside.className='drawer';aside.role='dialog';aside.setAttribute('aria-modal','true');aside.setAttribute('aria-label',spec.title);
 const title=document.createElement('h2');title.textContent=spec.title;
 const info=document.createElement('p');info.className='muted';info.textContent=spec.fromRow?'запись '+context.id+' · ревизия '+context.revision:'новая операция · транзакционный серверный журнал';
 const form=document.createElement('form');form.className='stack';
 const message=document.createElement('div');message.setAttribute('role','alert');
 const button=document.createElement('button');button.type='submit';button.className='btn brand';button.textContent='сохранить в CORE';
 const close=document.createElement('button');close.type='button';close.className='btn subtle';close.textContent='закрыть';
 close.onclick=()=>{root.textContent=''};
 const fields=document.createElement('div');fields.className='stack';
 const clearableForOrder=new Set(['parameters','next_action','next_action_at','production_deadline','delivery_at','assignee','proposed_price']);
 const clearChoices=new Map();
 const refs={};
 const needed=[...new Set(spec.fields.map(f=>f.type).filter(x=>['clients','orders','stock'].includes(x)))];
 try{await Promise.all(needed.map(async n=>{refs[n]=await read(n)}))}
 catch(e){message.textContent='справочник недоступен: '+e.message}
 for(const f of spec.fields){
  const label=document.createElement('label');label.textContent=f.title;
  const initial=f.name==='status'&&name==='change_order_status'?undefined:f.name==='agreed_price'&&name==='agree_order_price'?undefined:f.name==='details'?(context.details&&typeof context.details==='object'?context.details.note||'':undefined):context[f.name];
  const el=inputElement(f,initial,refs);
  label.append(el);fields.append(label);
  if(name==='update_order'&&clearableForOrder.has(f.name)){
   const clearRow=document.createElement('label');clearRow.className='clear-row';clearRow.style.display='flex';clearRow.style.alignItems='center';clearRow.style.gap='8px';clearRow.style.fontSize='12px';clearRow.style.color='var(--secondary,#765C50)';
   const clear=document.createElement('input');clear.type='checkbox';clear.style.width='18px';clear.style.height='18px';clear.style.minHeight='18px';clear.style.flex='0 0 18px';clear.setAttribute('aria-label','очистить поле: '+f.title);
   const caption=document.createElement('span');caption.textContent='очистить поле';
   clearRow.append(clear,caption);
   clear.onchange=()=>{el.disabled=clear.checked;if(clear.checked)el.required=false};
   fields.append(clearRow);clearChoices.set(f.name,clear);
  }
 }
 if(name==='record_inventory_count'){
  const note=document.createElement('p');note.className='alert';
  note.textContent='пересчитай материал физически сейчас. дата должна быть сегодняшней по Батуми. система запишет время подсчёта и пересчитает только движения после него. повторный подсчёт в тот же день требует причины, предыдущая запись сохранится.';
  aside.append(note);
 }
 if(!who.writes_enabled){
  const note=document.createElement('p');note.className='alert';note.textContent='режим миграции: запись отключена на сервере. форму можно просмотреть, отправка заблокирована.';
  aside.append(note);button.disabled=true
 }
 const commands=document.createElement('div');commands.className='row';commands.append(button,close);
 form.append(fields,message,commands);
 aside.append(title,info,form);overlay.append(aside);root.append(overlay);
 overlay.onclick=e=>{if(e.target===overlay)close.click()};
 form.onsubmit=async e=>{
  e.preventDefault();if(!who.writes_enabled)return;
  const payload={};
  if(spec.fromRow){payload.id=context.id;payload.expected_revision=context.revision}
  if(name==='reverse_payment'){delete payload.id;delete payload.expected_revision;payload.payment_id=context.id}
  if(name==='record_content_metrics'){delete payload.id;delete payload.expected_revision;payload.content_id=context.id}
  try{
   for(const f of spec.fields){
    const el=form.elements.namedItem(f.name);
    if(clearChoices.get(f.name)?.checked){payload[f.name]=null;continue}
    const x=value(f,el);if(x!==undefined)payload[f.name]=x
   }
   if(name==='record_expense'&&payload.fact_type==='оценка'&&payload.money_movement!=='не подтверждено')throw Error('оценка не может быть проведённым платежом');
   if(name==='record_expense'&&payload.accounting_kind==='прямой расход'&&!payload.order_id)throw Error('для прямых затрат укажи заказ');
   if(name==='record_production'&&!payload.writeoff_ids)payload.writeoff_ids=[];
   if(name==='update_design_task'&&payload.details)payload.details={...(context.details&&typeof context.details==='object'?context.details:{}),...payload.details};
   const critical=['update_order','agree_order_price','amend_order_price','change_order_status','record_payment','reverse_payment','record_expense','record_receipt','record_writeoff','record_production','record_inventory_count','record_decision','record_content_metrics'];
   if(critical.includes(name)){
    const subject=payload.id||payload.order_id||payload.payment_id||payload.sku||'запись';
    const amount=payload.amount===undefined?'':' · '+payload.amount+' ₾';
    if(!window.confirm('подтвердить операцию «'+spec.title+'» для '+subject+amount+'? изменение попадёт в журнал CORE.'))return;
   }
   button.disabled=true;message.className='muted';message.textContent='отправка…';
   // Keep the same request ID on ambiguous failures: prevent duplicates from a retry.
   if(!form.dataset.requestId)form.dataset.requestId=crypto.randomUUID();
   let result;
   try{result=await send(name,form.dataset.requestId,payload)}
   catch(err){message.className='alert error';message.textContent='сервер не подтвердил операцию: '+err.message+'. при повторе используется тот же ключ запроса.';button.disabled=false;return}
   message.className='alert success';message.textContent='сервер подтвердил: '+(result.id||'операция проведена');
   try{await onDone(name,result);root.textContent=''}
   catch(err){message.className='alert success';message.textContent='операция сохранена, но обновление экрана не удалось: '+err.message+'; обнови страницу.'}
  }catch(err){message.className='alert error';message.textContent='форма не отправлена: '+err.message;button.disabled=false}
 };
 aside.querySelector('input,select,textarea')?.focus();
}
return {open,specs:S}
})();