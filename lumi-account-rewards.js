(()=>{'use strict';
const C=window.LumiCloud,P=window.LumiPlatform,S=window.LumiServer;if(!C||!P||!S)return;
const number=n=>Number(n||0).toLocaleString('az-AZ');
function paint(){const state=P.state;if(!state)return;let summary=document.getElementById('lumi-account-summary');if(!summary){const host=document.querySelector('.profile-hero,#home-page .home-content');if(host){summary=document.createElement('section');summary.id='lumi-account-summary';summary.className='profile-card';summary.style.cssText='padding:14px 18px;border:1px solid #ffcb7160;border-radius:18px;background:#29151dc9;color:#fff0cd;margin:12px 0';host.prepend(summary)}}
if(summary){summary.replaceChildren();for(const text of ['Əsas hesab: '+number(state.lifetime_balance)+' LUMI','Bu gün: '+number(state.daily_earned)+' / '+number(state.daily_limit)+' LUMI','Gündəlik limit Bakı vaxtı ilə 00:00-da yenilənir. Əsas hesab sıfırlanmır.']){const line=document.createElement('p');line.textContent=text;line.style.margin='5px 0';summary.append(line)}}
const profile=document.getElementById('profile-points');if(profile)profile.textContent=number(state.lifetime_balance)+' LUMI · əsas hesab';
}
window.addEventListener('lumi:platform',paint);C.ready.then(()=>P.refresh(true)).then(paint);
})();
