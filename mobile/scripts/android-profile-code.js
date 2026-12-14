(() => {
  const card = document.createElement('section');
  card.className = 'profile-card';
  card.hidden = true;
  const labels = {
    az: ['Mənim promokodum', 'Fərdi promokodunuzu kopyalaya və dəstək xidmətinə hesabınızı tapmaq üçün göndərə bilərsiniz.', 'Promokodu kopyala', 'Promokod kopyalandı', 'Kopyalama alınmadı. Kodu seçib kopyalayın.'],
    en: ['My promo code', 'Copy your personal code to help support find your account.', 'Copy promo code', 'Promo code copied', 'Copy failed. Select and copy the code.'],
    ru: ['Мой промокод', 'Скопируйте свой код, чтобы служба поддержки могла найти ваш аккаунт.', 'Скопировать промокод', 'Промокод скопирован', 'Не удалось скопировать. Выделите и скопируйте код.']
  };
  const strings = labels[document.documentElement.lang.split('-')[0]] || labels.az;
  card.innerHTML = '<h2></h2><p></p><div style="display:flex;align-items:center;gap:12px"><code style="flex:1;min-width:0;overflow-wrap:anywhere;color:#ffdc96;user-select:all"></code><button class="button-soft" style="min-width:48px;min-height:48px">⧉</button></div><small role="status" aria-live="polite"></small>';
  document.querySelector('.profile-hero').after(card);
  const code = card.querySelector('code');
  const copy = card.querySelector('button');
  const notice = card.querySelector('small');
  card.querySelector('h2').textContent = strings[0];
  card.querySelector('p').textContent = strings[1];
  copy.setAttribute('aria-label', strings[2]);
  let timer;
  function render() {
    const state = window.LumiCloud.state;
    const value = state.status === 'signedIn' ? state.account?.promoCode : '';
    if (code.textContent !== (value || '')) {
      notice.textContent = '';
      copy.textContent = '⧉';
      code.textContent = value || '';
    }
    card.hidden = !value;
  }
  copy.onclick = async () => {
    const value = code.textContent;
    if (!value) return;
    try {
      await navigator.clipboard.writeText(value);
      if (code.textContent !== value) return;
      copy.textContent = '✓';
      notice.textContent = strings[3];
      if (!matchMedia('(prefers-reduced-motion: reduce)').matches)
        copy.animate([{transform:'scale(.9)'}, {transform:'scale(1)'}], 170);
      clearTimeout(timer);
      timer = setTimeout(() => { copy.textContent = '⧉'; }, 1800);
    } catch { notice.textContent = strings[4]; }
  };
  window.addEventListener('lumi:cloud', render);
  window.LumiCloud.ready.then(render);
  render();
})();
