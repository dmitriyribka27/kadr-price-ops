'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const source=fs.readFileSync('core-actions.js','utf8');
new vm.Script(source,{filename:'core-actions.js'});
const context={window:{}};
vm.runInNewContext(source,context,{filename:'core-actions.js'});
const actions=context.window.KadrCoreForms.specs;
const names=actions.update_order.fields.map(f=>f.name);
for(const required of ['parameters','next_action','next_action_at','production_deadline','delivery_at','assignee','proposed_price'])
 assert.ok(names.includes(required),'missing update_order field: '+required);
assert.ok(source.includes('clearChoices.get(f.name)?.checked'),'explicit clear must send JSON null, not omit');
assert.ok(source.includes("payload[f.name]=null"),'null clearing not present');
assert.ok(source.includes("const critical=['update_order'"),'updating order requires confirmation');
assert.ok(actions.change_order_status.fields.some(f=>f.name==='evidence'&&f.required),'status requires evidence');
assert.ok(actions.record_payment.fields.some(f=>f.name==='evidence'&&f.required),'payment requires evidence');
assert.ok(actions.record_client_activity.fields.some(f=>f.name==='happened_at'&&f.required),'activity date required');
console.log('CORE_FORMS_PASS: delivery field, explicit null clearance, status/payment evidence');
