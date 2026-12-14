import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
const mobile=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..'),root=path.dirname(mobile),stage=await fs.mkdtemp(path.join(root,'work/Lumi-iOS-2.1.0-source-'));
await fs.mkdir(stage,{recursive:true});
for(const name of await fs.readdir(root)){
 if(/\.(html|css|js|jpg|png|svg|wav|webmanifest)$/.test(name)&&!/^admin[.-]|^sw\.js$|^assets-(?:gift-cards|prize-5|prize-10)\./.test(name))await fs.copyFile(path.join(root,name),path.join(stage,name));
}
await fs.cp(path.join(root,'tiles-assets'),path.join(stage,'tiles-assets'),{recursive:true});
const dest=path.join(stage,'mobile');await fs.mkdir(dest,{recursive:true});
for(const name of ['package.json','package-lock.json','capacitor.config.json','native-bridge.js','push-client.js','IOS-HAZIRLIQ.md'])await fs.copyFile(path.join(mobile,name),path.join(dest,name));
await fs.cp(path.join(mobile,'ios'),path.join(dest,'ios'),{recursive:true,filter:src=>!/\.(?:rar|zip|ipa|p8|p12|mobileprovision)$/i.test(src)&&!/(?:^|[\\/])(?:public|Pods|build|DerivedData|xcuserdata|output)(?:[\\/]|$)/.test(src)});
await fs.cp(path.join(mobile,'assets'),path.join(dest,'assets'),{recursive:true});
await fs.mkdir(path.join(dest,'scripts'),{recursive:true});
for(const name of ['build-web.mjs','configure-native.mjs','configure-ios.mjs','prepare-ios.mjs','android-profile-code.js','build-ios-simulator.sh','build-ios-release.sh','package-ios-source.mjs'])await fs.copyFile(path.join(mobile,'scripts',name),path.join(dest,'scripts',name));
await fs.mkdir(path.join(stage,'.github/workflows'),{recursive:true});
for(const name of ['ios-simulator.yml','ios-testflight.yml'])await fs.copyFile(path.join(root,'.github/workflows',name),path.join(stage,'.github/workflows',name));
await fs.copyFile(path.join(mobile,'IOS-HAZIRLIQ.md'),path.join(stage,'OXU-MENI.md'));
for(const name of ['IOS-IMPLEMENTATION-RESULTS.md','IOS-TECHNICAL-AUDIT-2026-11-16.md']){try{await fs.copyFile(path.join(root,name),path.join(stage,name))}catch(error){if(error.code!=='ENOENT')throw error}}
await fs.cp(path.join(root,'.github/scripts'),path.join(stage,'.github/scripts'),{recursive:true});
console.log(stage);
