import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
import {readFileSync, writeFileSync} from 'node:fs';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
for(const args of [['scripts/build-web.mjs'],['node_modules/@capacitor/cli/bin/capacitor','sync','ios'],['scripts/configure-native.mjs','ios'],['scripts/configure-ios.mjs']]){const result=spawnSync(process.execPath,args,{cwd:root,stdio:'inherit'});if(result.status!==0)process.exit(result.status||1)}
console.log('iOS assets prepared. Native compilation/signing still require macOS and Xcode.');

// Decode the lossless, opaque 1024px App Store icon after Capacitor sync.
writeFileSync(path.join(root,'ios/App/App/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png'), Buffer.from(readFileSync(path.join(root,'assets/app-icon-1024.png.base64'),'utf8').trim(),'base64'));
const assets=path.join(root,'ios/App/App/public');
function rewriteAsset(name, transform) {
 const target=path.join(assets,name);
 writeFileSync(target,transform(readFileSync(target,'utf8')));
}
writeFileSync(path.join(assets,'profile-code.js'),readFileSync(path.join(root,'scripts/android-profile-code.js')));
rewriteAsset('profile.html',html=>html
 .replace(/<section class="profile-card" id="invite"[^>]*>[\s\S]*?<\/section>/,'')
 .replace(/<script>\/\* Referral program retired[\s\S]*?<\/script>/,'')
 .replace('</body>','<script src="profile-code.js"></script></body>'));
rewriteAsset('profile.js',js=>js
 .replace(/\$\('promo-code'\)\.textContent=[^;]*;/g,'')
 .replace(/\$\('copy-code'\)\.onclick=[\s\S]*?(?=\$\('profile-instagram'\)\.onclick)/,''));
rewriteAsset('lumi-account-rewards.js',js=>js.replace('.profile-hero,#home-page .home-content','.profile-hero'));
rewriteAsset('lumi-ads.js',js=>{
 const begin=js.indexOf('function eligible(){'), end=js.indexOf('async function interstitial',begin);
 const stage=js.indexOf('async function checkpoint(){'), api=js.indexOf('global.LumiAds={',stage);
 if(begin<0||end<0||stage<0||api<0)throw Error('Review iOS interstitial bridge');
 // This release treats every iOS session as age unknown. Use result boundaries only.
 return js.slice(0,begin)+'function eligible(){return Date.now()-lastShown>=Math.max(120,Number(rule("ad_interval_seconds",120))||120)*1000}\n'+js.slice(end,stage)+'async function checkpoint(){return false}\n'+js.slice(api);
});
const resultHooks = [
  ['merge9.html','if(globalThis.LumiAds)LumiAds.loss(finishResult);else finishResult()', 'finishResult();globalThis.LumiAds?.loss()'],
  ['space-runner.html','if(globalThis.LumiAds)LumiAds.loss(finishGameOver);else finishGameOver()', 'finishGameOver();globalThis.LumiAds?.loss()'],
  ['silly-cat.html','if(globalThis.LumiAds)LumiAds.loss(showResult);else showResult();', 'showResult();globalThis.LumiAds?.loss();'],
  ['fruit-ninja.html',"showDemoAd('gameover',showGameOver)",'showGameOver();globalThis.LumiAds?.loss()'],
  ['flappy.html',"showAd('hitAd')",'gameOver();globalThis.LumiAds?.loss()'],
  ['blast-puzzle.html','saveRun();finishBlockLoss()}','saveRun();finishBlockLoss();globalThis.LumiAds?.loss()}']
];
for(const [name,oldHook,newHook] of resultHooks){
  const target=path.join(assets,name);
  const html=readFileSync(target,'utf8');
  if(!html.includes(oldHook)&&!html.includes(newHook))throw Error('Review result hook in '+name);
  writeFileSync(target,html.replace(oldHook,newHook));
}

