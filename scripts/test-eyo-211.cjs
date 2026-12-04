const fs=require('fs'),vm=require('vm'),assert=require('node:assert/strict'),crypto=require('crypto'),C=require('../eyo-core');
const context={window:{}};vm.runInNewContext(fs.readFileSync('eyo-data.js','utf8'),context);const data=JSON.parse(JSON.stringify(context.window.EyoData));
const original=require('../work/eyo-211/original-data.json'),lexicon=new Set(data.lexicon),signatures=new Set();
assert.deepEqual(data.levels.slice(0,2000),original.levels);assert.equal(data.levels.length,10000);assert.equal(lexicon.size,data.lexicon.length);
assert.equal(C.normalize('i ı I İ ç ə ö ü ş ğ'),'İ I I İ Ç Ə Ö Ü Ş Ğ');assert.equal(C.lower('İ I Ç Ə Ö Ü Ş Ğ'),'i ı ç ə ö ü ş ğ');assert.equal(C.normalize('I\u0307'),'İ');
for(const w of data.lexicon){assert.match(w,/^[ABCÇDEƏFGĞHXIİJKQLMNOÖPRSŞTUÜVYZ]{3,12}$/u);assert.equal(w,C.normalize(w));}
const actual={Asan:0,Orta:0,'Çətin':0,Ekspert:0},grids=new Map(),usedNew=new Set(),newHidden=new Set();
for(const [index,l]of data.levels.entries()){
 assert.equal(l.id,index+1);assert.equal(C.validate(l),true);const sig=[...l.words].sort().join('|');assert(!signatures.has(sig),'Duplicate '+l.id);signatures.add(sig);
 for(const w of [...l.words,...l.hidden]){
  assert(lexicon.has(w),'Not in approved lexicon '+w);const letters=Array.from(l.letters),path=[];for(const c of w){const i=letters.indexOf(c);assert(i>=0);path.push(i);letters[i]=null}assert.equal(new Set(path).size,path.length);
 }
 if(l.id<=2000)continue;
 actual[l.difficulty]++;assert(l.letters.length<=8);assert.equal(l.reward,C.reward(l.id));
 const previous=new Set([...data.levels[index-1].words,...data.levels[index-1].hidden]);for(const w of [...l.words,...l.hidden])assert(!previous.has(w),'Adjacent repetition '+l.id+' '+w);
 if(['Çətin','Ekspert'].includes(l.difficulty))assert(!['Çətin','Ekspert'].includes(data.levels[index-1].difficulty),'Adjacent hard levels');
 const rows=Math.max(...l.layout.map(p=>p.row+(p.dir==='v'?p.word.length:1))),cols=Math.max(...l.layout.map(p=>p.col+(p.dir==='h'?p.word.length:1)));assert(rows<=9&&cols<=9);
 grids.set(rows+'x'+cols,l.id);for(const w of l.words)if(!original.lexicon.includes(w))usedNew.add(w);for(const w of l.hidden)if(!original.lexicon.includes(w))newHidden.add(w);
}
assert.deepEqual(actual,{Asan:3200,Orta:3200,'Çətin':1200,Ekspert:400});
for(let start=2000;start<data.levels.length;start+=20){const group=data.levels.slice(start,start+20),count={Asan:0,Orta:0,'Çətin':0,Ekspert:0};for(const l of group)count[l.difficulty]++;assert.deepEqual(count,{Asan:8,Orta:8,'Çətin':3,Ekspert:1});}
const allowed29=new Set(['flappy.html','lumi-platform.js','lumi-community.js','mobile/native-bridge.js','mobile/android/app/src/main/java/az/playlumio/app/LumiAdsPlugin.java']);const hashes=require('../work/eyo-211/protected-hashes.json');for(const [file,hash]of Object.entries(hashes).filter(([file])=>!process.env.LUMI_RELEASE_29||!allowed29.has(file)))assert.equal(crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex'),hash,'Protected file changed: '+file);
const result={testedLevels:10000,newLevels:8000,unsolvable:0,duplicates:0,invalidCrossings:0,adjacentRepetitionsNew:0,adjacentHard:0,distributionNew:actual,oldLevelsUnchanged:2000,protectedFilesUnchanged:Object.keys(hashes).filter(file=>!process.env.LUMI_RELEASE_29||!allowed29.has(file)).length,approvedWords:data.lexicon.length,newWordsUsedAsMain:usedNew.size,newWordsUsedAsBonus:newHidden.size,gridShapes:[...grids].map(([shape,id])=>({shape,id}))};
fs.writeFileSync('work/eyo-211/content-test.json',JSON.stringify(result,null,2));console.log(JSON.stringify({...result,gridShapes:grids.size}));
