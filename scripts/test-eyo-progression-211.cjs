const fs=require('fs'),vm=require('vm'),assert=require('assert/strict'),crypto=require('crypto'),C=require('../eyo-core'),data={window:{}};
vm.runInNewContext(fs.readFileSync('eyo-data.js','utf8'),data);
const storage=new Map(),context={window:{dispatchEvent(){},addEventListener(){}},EyoData:data.window.EyoData,EyoCore:C,localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v)},navigator:{onLine:true},CustomEvent:class{},crypto:crypto.webcrypto,console,setTimeout,clearTimeout,setInterval:()=>0};
vm.runInNewContext(fs.readFileSync('eyo-cloud.js','utf8'),context);
(async()=>{const cloud=context.window.EyoCloud;await cloud.init();assert.equal(cloud.mode,'practice');
 for(const id of [400,2000,9999,10000]){cloud.state.progress.unlocked=id;await cloud.start(id);for(const w of cloud.run.level.words)await cloud.word(w);assert.equal(cloud.run.status,'completed');assert.equal(cloud.state.progress.unlocked,Math.min(10000,id+1));assert.equal(cloud.state.balance,null);const coins=cloud.state.progress.coins;await cloud.word(cloud.run.level.words[0]);assert.equal(cloud.state.progress.coins,coins)}
 const before=cloud.run.id;const snapshot=storage.get('eyo-practice-v1');assert(snapshot);const restored={...context,window:{dispatchEvent(){},addEventListener(){}}};vm.runInNewContext(fs.readFileSync('eyo-cloud.js','utf8'),restored);await restored.window.EyoCloud.init();assert.equal(restored.window.EyoCloud.run.id,before);assert.equal(restored.window.EyoCloud.state.progress.unlocked,10000);
 console.log('PASS guest progression 400→401, 2000→2001, 9999→10000, final cap; replay deduplication; persisted progress restored; no practice LUMI.');
})().catch(e=>{console.error(e);process.exit(1)});
