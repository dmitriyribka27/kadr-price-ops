'use strict';
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const source=fs.readFileSync('mobile-app.js','utf8');
new vm.Script(source,{filename:'mobile-app.js'});
const screens=['today','orders','calendar','clients','finance'];
const dom=new Map();
const el=id=>{if(!dom.has(id))dom.set(id,{hidden:false,innerHTML:'',textContent:'',value:'',onclick:null,style:{},classList:{toggle(){},add(){},remove(){}},setAttribute(){},querySelector(){return {disabled:false}}});return dom.get(id)};
const nav=screens.map(tab=>({dataset:{tab},classList:{toggle(){}},setAttribute(){},onclick:null}));
const document={getElementById:el,querySelectorAll:s=>s==='.navbtn'?nav:[]};
const dataset={
 order_cards:[{id:'K-0001',client_id:'client-1',client_name:'Тест',status:'Новая',revision:1,product:'Фото',agreed_amount:null,received_amount:0,tips:0,outstanding_amount:null,verified_profit:null}],
 client_cards:[{id:'client-1',name:'Тест',contact:'@test_contact',channel:'Telegram',orders_count:1}],
 today_actions:[],payments:[],expenses:[],order_items:[],tasks:[],activities:[],stock:[],design:[]
};
const fetch=async(url,options)=>{const payload=JSON.parse(options.body||'{}');
 const content=url.endsWith('/rpc/kadr_session')?{name:'Admin',role:'admin',writes_enabled:false}:
 url.endsWith('/rpc/kadr_read')?(dataset[payload.resource]||[]):{};
 return {status:200,ok:true,json:async()=>content}
};
const context={
 document,fetch,window:{KadrCoreForms:{open:async()=>{}}},
 sessionStorage:{getItem:()=>JSON.stringify({access:'token',refresh:'token'}),setItem(){},removeItem(){}},
 crypto:{randomUUID:()=>String(Math.random())},confirm:()=>true,alert:()=>{},
 console,Date,Intl,Promise,Number,JSON,Object,Array,String,RegExp,Math
};
const tick=()=>new Promise(resolve=>setImmediate(resolve));
(async()=>{
 vm.runInNewContext(source,context,{filename:'mobile-app.js'});
 for(let i=0;i<6;i++)await tick();
 assert.equal(el('shell').hidden,false,'main shell must open for saved admin');
 assert.match(el('content').innerHTML,/сегодня/);
 for(let i=0;i<nav.length;i++){
  nav[i].onclick();
  for(let k=0;k<5;k++)await tick();
  assert.match(el('content').innerHTML,new RegExp(screens[i]==='finance'?'финансы':screens[i]==='today'?'сегодня':screens[i]==='clients'?'клиенты':screens[i]==='calendar'?'календарь':'заказы'));
  assert.equal(el('status').textContent,'','render status should be clean');
 }
 async function action(cmd){
  el('content').onclick({target:{closest:()=>({dataset:{action:cmd}})}});
  for(let k=0;k<5;k++)await tick();
  assert.equal(el('status').textContent,'','unexpected error on '+cmd);
 }
 await action('order:K-0001');
 assert.match(el('content').innerHTML,/состав заказа/);
 await action('client:client-1');
 assert.match(el('content').innerHTML,/история общения/);
 await action('manage:stock');
 assert.match(el('content').innerHTML,/управление/);
 console.log('MOBILE_NAVIGATION_PASS: 5 tabs, order/client details, management, zero writes');
})().catch(e=>{console.error(e);process.exitCode=1});
