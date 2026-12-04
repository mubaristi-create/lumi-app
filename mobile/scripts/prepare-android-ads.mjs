import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
// Android-only postprocessor: shared web and iOS assets remain untouched.
const file=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../android/app/src/main/assets/public/lumi-ads.js');
let s=fs.readFileSync(file,'utf8');
if(!s.includes('LUMI_ANDROID_FAMILIES_28')){
 const replace=(a,b)=>{if(!s.includes(a))throw Error('Android ad bridge changed: patch requires review');s=s.replace(a,b)};
 replace("if(ready&&!ready.interstitialReady)","if(!ready?.fullScreenAllowed)return{shown:false,status:'age_restricted'};if(ready&&!ready.interstitialReady)");
 replace('native().showInterstitial()','native().showInterstitial({placement:checkpoint?\'mid_game\':\'natural_break\'})');
 replace("const started=await rpc('lumi_rewarded_start'","if(!diag?.fullScreenAllowed){status('Mükafatlı reklam bu yaş qrupu üçün əlçatan deyil.');return{shown:false,rewarded:false,verified:false,status:'age_restricted'}}\n const started=await rpc('lumi_rewarded_start'");
 replace('stageMoves++;const interval=',"const safety=await timeout(native().diagnostics()).catch(()=>null);if(!safety?.fullScreenAllowed)return false;\n stageMoves++;const interval=");
 replace("await new Promise(resolve=>{button.onclick=resolve;dialog.addEventListener('cancel',e=>{e.preventDefault();resolve()},{once:true});dialog.showModal()});dialog.close();dialog.remove();", "const proceed=await new Promise(resolve=>{button.onclick=()=>resolve(true);dialog.addEventListener('cancel',e=>{e.preventDefault();resolve(false)},{once:true});dialog.addEventListener('close',()=>resolve(false),{once:true});dialog.showModal()});dialog.close();dialog.remove();if(!proceed){stageOpen=false;current.resume();return false}");
 s+='\n// LUMI_ANDROID_FAMILIES_28\n';fs.writeFileSync(file,s);
}
