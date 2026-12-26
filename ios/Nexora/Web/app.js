(() => {
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const byId = (id) => document.getElementById(id);
  const ico = (n) => `<svg><use href="#i-${n}"/></svg>`;
  const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

  /* ---------- данные сервера ---------- */
  const D = window.NEXORA || { files: [], stats: {}, me: { role: 'user', id: 'user', name: '' } };
  D.features = D.features || {};
  const rawFiles = D.files || [];
  const palettes = [['#9fb4b8', '#e8eef0'], ['#2f6d5f', '#a9d6c5'], ['#1b2a6b', '#6b8cff'], ['#0a7fa8', '#9ee6ff'], ['#8a5a2b', '#f0cf9a'], ['#5e72eb', '#ff9190']];
  const extFmt = (name, def) => {
    const p = String(name || '').split('.');
    return p.length > 1 ? p.pop().toUpperCase() : def;
  };

  const videos = rawFiles.filter((f) => f.isVideo).map((f, i) => ({
    id: String(f.id),
    title: f.title || f.name || 'Видео',
    name: f.name || f.title || 'video.mp4',
    dur: f.dur || '—',
    size: f.size || '',
    fmt: extFmt(f.name, 'MP4'),
    src: f.src || `/stream?id=${encodeURIComponent(f.id)}`,
    dl: f.src || `/download?id=${encodeURIComponent(f.id)}`,
    thumb: `/thumb?id=${encodeURIComponent(f.id)}`,
    c: f.c || palettes[i % palettes.length],
  }));

  const audios = rawFiles.filter((f) => !f.isVideo && f.kind !== 'photo').map((f) => ({
    id: String(f.id),
    title: f.title || f.name || 'Аудио',
    name: f.name || f.title || 'audio.mp3',
    art: f.art || f.size || 'Аудиофайл',
    dur: f.dur || '—',
    size: f.size || '',
    src: f.src || `/stream?id=${encodeURIComponent(f.id)}`,
    dl: f.src || `/download?id=${encodeURIComponent(f.id)}`,
  }));

  let ME = D.me || { role: 'user', id: 'user', name: '' };
  let isAdmin = ME.role === 'admin';
  let DISK = D.disk || null;

  const state = {
    view: 'home',
    sub: 'general',
    q: '',
    online: D.online !== false,
    pendingRegs: D.pendingRegs || 0,
    settings: Object.assign({ autoplay: true, thumbs: true, lang: 'ru', anim: true }, JSON.parse(localStorage.getItem('nx') || '{}')),
  };
  const save = () => {
    try { localStorage.setItem('nx', JSON.stringify(state.settings)); } catch (_) {}
  };

  /* ---------- локализация RU / EN ---------- */
  const I18N = {
    ru: {
      subtitle: 'Твой медиа-сервер',
      search: 'Поиск по библиотеке',
      usedLabel: 'Занято',
      freeLabel: 'Свободно',
      nav: { home: 'Главная', video: 'Видео', audio: 'Аудио', photo: 'Фото', settings: 'Настройки' },
    },
    en: {
      subtitle: 'Your media server',
      search: 'Search library',
      usedLabel: 'Used',
      freeLabel: 'Free',
      nav: { home: 'Home', video: 'Videos', audio: 'Audio', photo: 'Photos', settings: 'Settings' },
    },
  };
  function applyLang() {
    const t = I18N[state.settings.lang] || I18N.ru;
    const sub = $('[data-i18n="subtitle"]'); if (sub) sub.textContent = t.subtitle;
    const ul = $('[data-i18n="usedLabel"]'); if (ul) ul.textContent = t.usedLabel;
    const fl = $('[data-i18n="freeLabel"]'); if (fl) fl.textContent = t.freeLabel;
    const se = byId('search'); if (se) se.placeholder = t.search;
    $$('.nav[data-view]').forEach((b) => {
      const sp = $('span', b);
      if (sp && t.nav[b.dataset.view]) sp.textContent = t.nav[b.dataset.view];
    });
  }

  /* ---------- форматирование и утилиты ---------- */
  const two = (n) => (n < 10 ? '0' + n : '' + n);
  function fmtSize(n) {
    n = Number(n) || 0;
    if (n >= 1073741824) return (n / 1073741824).toFixed(1) + ' GB';
    if (n >= 1048576) return (n / 1048576).toFixed(1) + ' MB';
    if (n >= 1024) return (n / 1024).toFixed(1) + ' KB';
    return n + ' B';
  }
  function fmtDT(ms) {
    if (!ms) return '—';
    const d = new Date(Number(ms));
    if (isNaN(d.getTime())) return '—';
    return `${two(d.getDate())}.${two(d.getMonth() + 1)}.${d.getFullYear()} ${two(d.getHours())}:${two(d.getMinutes())}`;
  }
  function fmtDur(sec) {
    sec = Math.max(0, Math.floor(Number(sec) || 0));
    const h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), s = sec % 60;
    return h > 0 ? `${h}:${two(m)}:${two(s)}` : `${m}:${two(s)}`;
  }
  function copyStr(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(() => toast('Скопировано')).catch(() => toast('Не удалось скопировать'));
    } else {
      toast(text);
    }
  }
  let toastTimer = 0;
  function toast(t) {
    const el = byId('toast');
    if (!el) return;
    el.textContent = t;
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), 2600);
  }

  /* ---------- сетевые запросы и ошибки ---------- */
  function opErr(e) {
    const c = e && e.code;
    const map = {
      admin_required: 'Нужны права администратора',
      default_password: 'Сначала смените стандартный пароль администратора (Настройки → Аккаунты)',
      bad_current: 'Неверный текущий пароль',
      login_taken: 'Такой логин уже используется',
      rate_limited: 'Слишком много попыток. Подождите несколько минут',
      weak_password: 'Пароль слишком короткий (от 4 символов, у администратора от 6)',
      bad_name: 'Логин: 3–32 символа, буквы, цифры, точка, дефис, подчёркивание',
      bad_login: 'Логин: 3–32 символа, буквы, цифры, точка, дефис, подчёркивание',
      bad_secret: 'Укажите секретный вопрос и ответ (минимум 3 символа)',
      bad_limits: 'Проверьте лимит и интервалы времени',
      nothing_to_change: 'Ничего не изменено',
      not_allowed: 'Для этой учётной записи действие недоступно',
      protected: 'Эту учётную запись удалить нельзя',
      forbidden: 'Недостаточно прав',
      too_large: 'Файл слишком большой (до 12 МБ)',
      quota: 'Хранилище письма заполнено',
      bad_peer: 'Выберите собеседника',
      blocked: 'Устройство заблокировано',
    };
    return map[c] || 'Не удалось выполнить действие';
  }

  function lockCheck(j) {
    if (!j || !(j.error === 'time_limit' || j.error === 'schedule_blocked')) return false;
    byId('lkT').textContent = j.error === 'time_limit' ? 'Время на сервере закончилось' : 'Сейчас вход запрещён';
    byId('lkP').textContent = j.error === 'time_limit'
      ? 'Дневной лимит времени для этой учётной записи исчерпан. Доступ откроется завтра или когда администратор изменит ограничения.'
      : 'Администратор разрешил вход только в определённое время. Попробуйте позже.';
    const lk = byId('nxLock');
    if (lk && !lk.open) lk.showModal();
    return true;
  }

  function api(url) {
    return fetch(url, { credentials: 'same-origin', cache: 'no-store' }).then((r) => {
      if (r.status === 401) { location.replace('/'); throw new Error('401'); }
      return r.json().then((j) => {
        if (!r.ok) {
          lockCheck(j);
          const e = new Error((j && j.error) || ('HTTP ' + r.status));
          e.code = j && j.error;
          throw e;
        }
        return j;
      });
    });
  }

  function post(url, obj) {
    return fetch(url, {
      method: 'POST',
      credentials: 'same-origin',
      cache: 'no-store',
      headers: { 'Content-Type': 'application/json', 'X-Nexora': '1' },
      body: JSON.stringify(obj || {}),
    }).then((r) => {
      if (r.status === 401) { location.replace('/'); throw new Error('401'); }
      return r.json().then((j) => {
        if (!r.ok) {
          lockCheck(j);
          const e = new Error((j && j.error) || ('HTTP ' + r.status));
          e.code = j && j.error;
          throw e;
        }
        return j;
      });
    });
  }

  /* ---------- диалог подтверждения / ввода ---------- */
  let dlgCb = null;
  function dlg(opts, cb) {
    byId('dT').textContent = opts.title || '';
    byId('dP').textContent = opts.text || '';
    const inp = byId('dI');
    if (opts.input != null) {
      inp.hidden = false;
      inp.value = opts.input;
    } else {
      inp.hidden = true;
    }
    byId('dNo').hidden = opts.cancel === false;
    const yes = byId('dYes');
    yes.textContent = opts.ok || 'OK';
    yes.className = 'nx-btn ' + (opts.danger ? 'danger' : 'primary');
    dlgCb = cb;
    byId('nxDlg').showModal();
    if (opts.input != null) setTimeout(() => { inp.focus(); inp.select(); }, 50);
  }
  byId('dNo').addEventListener('click', () => { byId('nxDlg').close(); dlgCb = null; });
  byId('dYes').addEventListener('click', () => {
    const cb = dlgCb;
    const val = byId('dI').value;
    byId('nxDlg').close();
    dlgCb = null;
    if (cb) cb(val);
  });

  /* ---------- ленивая подгрузка миниатюр ---------- */
  const LZ = { io: null };
  if ('IntersectionObserver' in window) {
    LZ.io = new IntersectionObserver((entries) => {
      entries.forEach((en) => {
        if (!en.isIntersecting) return;
        const img = en.target;
        LZ.io.unobserve(img);
        const src = img.dataset.src;
        if (src && !img.getAttribute('src')) img.src = src;
      });
    }, { rootMargin: '300px' });
  }
  function observeLazy(root) {
    $$('img.lz', root).forEach((im) => {
      if (im._lz) return;
      im._lz = true;
      im.onload = () => {
        im.classList.add('ld');
        im.closest('.thumb')?.classList.add('has-img');
      };
      im.onerror = () => im.remove();
      if (LZ.io) LZ.io.observe(im);
      else im.src = im.dataset.src;
    });
  }

  /* ---------- шаблоны медиа ---------- */
  const thumbStyle = (v) => `background:linear-gradient(135deg,${v.c[0]},${v.c[1]})`;
  const videoRow = (v) => {
    const imgHtml = state.settings.thumbs && v.thumb
      ? `<img class="thumb-img lz" data-src="${esc(v.thumb)}" alt="">`
      : '';
    const titleShort = esc(v.title).slice(0, 26);
    return `
    <div class="row" role="button" tabindex="0" data-play="${esc(v.id)}">
      <div class="thumb" style="${state.settings.thumbs ? thumbStyle(v) : 'background:#cfdff5'}">
        ${imgHtml}
        <span class="t-title">${titleShort}</span>
        <span class="play">${ico('play')}</span><span class="dur">${esc(v.dur || '—')}</span>
      </div>
      <div class="meta"><h3 title="${esc(v.name)}">${esc(v.title)}</h3><p>${esc(v.fmt)}${v.size ? ' &bull; ' + esc(v.size) : ''}</p></div>
      <div class="row-actions">
        <a class="act-btn" href="${esc(v.dl)}" download="${esc(v.name)}" aria-label="Скачать" onclick="event.stopPropagation()">${ico('dl')}</a>
        <button class="more" data-more="${esc(v.id)}" aria-label="Действия">${ico('dots')}</button>
      </div>
    </div>`;
  };
  const stat = (cls, icon, n, label, view, idAttr = '') =>
    `<button class="stat ${cls}" data-go="${view}">${ico(icon)}<div><b data-count="${n}" ${idAttr}>0</b><span>${label}</span></div></button>`;

  const PH = { albums: null, album: null, name: '', items: [] };
  const DEV = { timer: 0 };
  const ABOUT = { timer: 0 };
  const ACC = { timer: 0, list: [], open: null, cb: null, reg: D.registrationOpen !== false, pend: D.pendingRegs || 0 };
  const MAIL = { peer: null, peers: [], me: {}, lastId: 0, timer: 0, tick: 0, rec: null, chunks: [], t0: 0 };
  const DAYN = ['Вс', 'Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб'];
  let DELARM = { id: '', t: 0 };

  function stopSubTimers() {
    clearInterval(DEV.timer); DEV.timer = 0;
    clearInterval(ABOUT.timer); ABOUT.timer = 0;
    clearInterval(ACC.timer); ACC.timer = 0;
    clearInterval(MAIL.timer); MAIL.timer = 0;
  }

  /* ---------- вкладки ---------- */
  const views = {
    home: () => {
      const vCount = (D.stats && D.stats.videos != null) ? D.stats.videos : videos.length;
      const aCount = (D.stats && D.stats.audio != null) ? D.stats.audio : audios.length;
      const pCount = (D.stats && D.stats.photos != null) ? D.stats.photos : 0;
      return `
      <section class="stats">
        ${stat('v', 'play-o', vCount, 'Видео', 'video')}
        ${stat('a', 'note', aCount, 'Аудио', 'audio')}
        ${stat('p', 'image', pCount, 'Фото', 'photo', 'id="homePhotoCount"')}
      </section>
      <div class="sec-head"><h2>Последние видео</h2><button class="link" data-go="video">Все ${ico('arrow')}</button></div>
      <div class="list">${videos.slice(0, 6).map(videoRow).join('') || '<p class="empty">Видео пока нет</p>'}</div>`;
    },
    video: () => {
      const l = videos.filter((v) => !state.q || v.name.toLowerCase().includes(state.q) || v.title.toLowerCase().includes(state.q));
      return `<div class="sec-head"><h2>Видео</h2><span class="link" style="cursor:default;font-size:16px;color:var(--muted)">${l.length} шт.</span></div>
        <div class="list">${l.map(videoRow).join('') || '<p class="empty">Ничего не найдено</p>'}</div>`;
    },
    audio: () => {
      const l = audios.filter((a) => !state.q || a.name.toLowerCase().includes(state.q) || a.title.toLowerCase().includes(state.q));
      return `<div class="sec-head"><h2>Аудио</h2><span class="link" style="cursor:default;font-size:16px;color:var(--muted)">${l.length} шт.</span></div>
        <div class="tracks">${l.map((a) => `
        <div class="track glass" role="button" tabindex="0" data-audio="${esc(a.id)}"><span class="cover">${ico('note')}</span>
        <div style="min-width:0;flex:1"><h3 style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${esc(a.title)}</h3><p>${esc(a.art)}</p></div>
        <span class="dur2">${esc(a.dur)}</span>
        <a class="act-btn" href="${esc(a.dl)}" download="${esc(a.name)}" aria-label="Скачать" onclick="event.stopPropagation()">${ico('dl')}</a>
        </div>`).join('') || '<p class="empty">Ничего не найдено</p>'}</div>`;
    },
    photo: () => `
      <div class="sec-head"><h2>Фото</h2><span class="link" id="photoSubtitle" style="cursor:default;font-size:16px;color:var(--muted)"></span></div>
      <div class="crumbs" id="pcrumbs"></div>
      <div id="lP"><p class="empty">Загрузка…</p></div>`,
    settings: () => {
      const subs = [
        ['general', 'gear', 'Основные'],
        ['devices', 'phone', 'Устройства'],
        ['accounts', 'user', 'Аккаунты'],
        ['mail', 'mail', 'Письмо', isAdmin && state.pendingRegs > 0 ? state.pendingRegs : 0],
        ['about', 'info', 'О сервере'],
      ];
      return `
      <div class="settings-shell">
        <div class="sec-head" style="margin-bottom:6px"><h2>Настройки</h2></div>
        <div class="set-tabs glass" role="tablist">
          ${subs.map(([id, ic, lbl, badge]) => `
            <button class="set-tab ${state.sub === id ? 'on' : ''}" data-sub="${id}" role="tab" aria-selected="${state.sub === id}">
              ${ico(ic)}<span>${lbl}</span>${badge ? `<span class="tab-badge">${badge}</span>` : ''}
            </button>`).join('')}
        </div>
        <div class="set-panel" id="setPanel"></div>
      </div>`;
    },
  };

  /* ---------- ФОТО: альбомы -> снимки ---------- */
  function photoCrumbs() {
    const el = byId('pcrumbs');
    if (!el) return;
    el.innerHTML = PH.album == null ? '' : `<button data-act="albums">${ico('back')} Все альбомы</button><span>/</span><b>${esc(PH.name)}</b>`;
  }
  function loadAlbums() {
    PH.album = null;
    photoCrumbs();
    const lp = byId('lP');
    if (!lp) return;
    lp.innerHTML = '<p class="empty">Загрузка…</p>';
    api('/api/photos').then((j) => {
      if (state.view !== 'photo') return;
      PH.albums = (j.albums || []).filter((a) => !state.q || a.name.toLowerCase().includes(state.q));
      const total = (j.albums || []).reduce((s, a) => s + (a.count || 0), 0);
      const sub = byId('photoSubtitle');
      if (sub) sub.textContent = `${total} шт.`;
      lp.innerHTML = PH.albums.length
        ? `<div class="gallery">${PH.albums.map((a) => `
          <button class="shot album" data-album="${esc(a.id)}" data-name="${esc(a.name)}">
            ${a.cover ? `<img class="shot-img lz" data-src="/photo?id=${encodeURIComponent(a.cover)}&thumb=1" alt="">` : ''}
            <div class="shot-info"><b>${esc(a.name)}</b><small>${a.count} фото</small></div>
          </button>`).join('')}</div>`
        : '<p class="empty">Фото не найдены</p>';
      observeLazy(lp);
    }).catch(() => {
      if (lp) lp.innerHTML = '<p class="empty">Не удалось загрузить фото</p>';
    });
  }
  function openAlbum(id, name) {
    PH.album = id;
    PH.name = name;
    photoCrumbs();
    const lp = byId('lP');
    if (!lp) return;
    lp.innerHTML = '<p class="empty">Загрузка…</p>';
    api(`/api/photos?album=${encodeURIComponent(id)}`).then((j) => {
      if (state.view !== 'photo' || PH.album !== id) return;
      PH.items = j.items || [];
      const shown = PH.items.filter((f) => !state.q || f.name.toLowerCase().includes(state.q));
      const sub = byId('photoSubtitle');
      if (sub) sub.textContent = `${shown.length} шт.`;
      lp.innerHTML = shown.length
        ? `<div class="gallery">${shown.map((f) => {
          const origIdx = PH.items.indexOf(f);
          return `<button class="shot" data-photo="${origIdx}" style="background:linear-gradient(135deg,#b7d6ff,#e6f1ff)">
            <img class="shot-img lz" data-src="/photo?id=${encodeURIComponent(f.id)}&thumb=1" alt="">
            <span>${esc(f.name)}</span>
          </button>`;
        }).join('')}</div>`
        : '<p class="empty">В альбоме нет фото</p>';
      observeLazy(lp);
    }).catch(() => {
      if (lp) lp.innerHTML = '<p class="empty">Не удалось открыть альбом</p>';
    });
  }

  /* ---------- НАСТРОЙКИ ---------- */
  const setRow = (k, t, d, checked) => `
    <div class="set glass">
      <div><h3>${t}</h3><p>${d}</p></div>
      <button class="switch" role="switch" data-set="${k}" aria-checked="${checked}" aria-label="${t}"></button>
    </div>`;

  function fsElem() { return document.fullscreenElement || document.webkitFullscreenElement || null; }
  function toggleFs() {
    const d = document.documentElement;
    if (!(d.requestFullscreen || d.webkitRequestFullscreen)) { toast('Этот браузер не поддерживает полный экран'); return; }
    if (fsElem()) { (document.exitFullscreen || document.webkitExitFullscreen).call(document); return; }
    try {
      const p = d.requestFullscreen ? d.requestFullscreen({ navigationUI: 'hide' }) : d.webkitRequestFullscreen();
      if (p && p.catch) p.catch(() => toast('Не удалось включить полный экран'));
    } catch (_) {}
  }

  function renderSettingsSub() {
    const panel = byId('setPanel');
    if (!panel) return;
    stopSubTimers();
    $$('.set-tab').forEach((b) => {
      const on = b.dataset.sub === state.sub;
      b.classList.toggle('on', on);
      b.setAttribute('aria-selected', String(on));
    });

    if (state.sub === 'general') {
      panel.innerHTML = `<div class="settings">
        ${setRow('autoplay', 'Автовоспроизведение', 'Запускать видео и аудио сразу после открытия', state.settings.autoplay)}
        ${setRow('thumbs', 'Превью видео', 'Показывать кадры и обложки в списках', state.settings.thumbs)}
        ${setRow('anim', 'Плавная анимация', 'Анимация переходов и карточек интерфейса', state.settings.anim)}
        <div class="set glass"><div><h3>Полный экран</h3><p>Скрыть строку состояния и кнопки навигации</p></div>
          <button class="switch" id="fsSw" role="switch" aria-checked="${!!fsElem()}" aria-label="Полный экран"></button></div>
        <div class="set glass"><div><h3>Язык интерфейса</h3><p>Применяется сразу для основных разделов</p></div>
          <select class="nx-select" data-lang><option value="ru">Русский</option><option value="en">English</option></select></div>
        <div class="set glass"><div><h3>Адрес сервера</h3><p>${esc(D.address || location.host || 'localhost')}</p></div>
          <button class="nx-btn" data-copyaddr>${ico('copy')}Копировать</button></div>
      </div>`;
      $('[data-lang]', panel).value = state.settings.lang;
      byId('fsSw').addEventListener('click', toggleFs);
    } else if (state.sub === 'devices') {
      panel.innerHTML = `
        <div class="sub-bar">
          <h3>Подключены к серверу</h3>
          <small class="nx-note" id="devCount"></small>
        </div>
        <div class="dev-list" id="devs"><p class="empty">Загрузка…</p></div>
        <p class="nx-note" style="margin-top:10px">${isAdmin ? 'Устройство можно заблокировать — тогда оно потеряет доступ к серверу.' : 'Блокировать устройства может только администратор.'}</p>`;
      loadDevices();
      DEV.timer = setInterval(() => { if (state.view === 'settings' && state.sub === 'devices') loadDevices(); }, 8000);
    } else if (state.sub === 'accounts') {
      panel.innerHTML = `
        <div class="sub-bar">
          <h3>Учётные записи</h3>
          <div style="display:flex;align-items:center;gap:10px;flex-wrap:wrap">
            <small class="nx-note" id="accMe"></small>
            <button class="nx-btn primary" id="accNew" style="display:none">+ Создать</button>
          </div>
        </div>
        <div id="accBanner"></div>
        <div class="set glass" id="regBar" style="display:none">
          <div><h3>Заявки на регистрацию</h3><p>Пользователи подают заявку на странице входа, одобряет администратор в разделе «Письмо»</p></div>
          <button class="switch ${ACC.reg ? 'on' : ''}" id="regSw" role="switch" aria-checked="${ACC.reg}" aria-label="Приём заявок"></button>
        </div>
        <div id="ap-create" class="acc-panel glass"></div>
        <div class="dev-list" id="accList"><p class="empty">Загрузка…</p></div>
        <p class="nx-note">Ограничения и данные другой учётной записи меняет только администратор. Свой логин и пароль можно сменить, зная текущий пароль.</p>`;
      byId('accNew').addEventListener('click', accCreatePanel);
      byId('regSw').addEventListener('click', () => {
        if (!isAdmin) return;
        post('/api/accounts/settings', { registrationOpen: !ACC.reg }).then(() => {
          ACC.reg = !ACC.reg;
          byId('regSw').setAttribute('aria-checked', String(ACC.reg));
          toast(ACC.reg ? 'Заявки на регистрацию принимаются' : 'Приём заявок закрыт');
        }).catch((e) => toast(opErr(e)));
      });
      ACC.open = null;
      loadAcc();
      ACC.timer = setInterval(() => {
        if (state.view === 'settings' && state.sub === 'accounts' && !ACC.open) loadAcc();
      }, 5000);
    } else if (state.sub === 'mail') {
      panel.innerHTML = `
        <div class="mail-box">
          <div class="mthreads glass" id="mThreads"><p class="empty">Загрузка…</p></div>
          <div class="mconv glass">
            <div class="mhead">
              <div class="mhead-info"><b id="mTitle">Выберите собеседника</b><small id="mSub">Обмен сообщениями и файлами по локальной сети</small></div>
              <button class="nx-btn" id="mName">Моё имя</button>
            </div>
            <div class="mmsgs" id="mMsgs"><p class="empty">Выберите диалог слева</p></div>
            <div class="mprog" id="mProg"></div>
            <div class="mcomp" id="mComp" style="display:none">
              <button class="act-btn" id="mAttach" aria-label="Прикрепить файл">${ico('attach')}</button>
              <input class="nx-input" id="mText" placeholder="Сообщение" maxlength="4000" autocomplete="off">
              <button class="nx-btn primary" id="mSend">Отправить</button>
              <input type="file" id="mFile" hidden>
            </div>
          </div>
        </div>`;
      bindMailEvents();
      startMail();
    } else if (state.sub === 'about') {
      panel.innerHTML = `
        <div class="set-head-card glass">
          <svg class="logo"><use href="#i-logo"/></svg>
          <div><h3>Nexora <span>Media</span></h3><p class="nx-note">Версия <span id="aboutVer">${esc(D.version || '1.0')}</span> · <span id="aboutUpd">Обновление каждые 5 с</span></p></div>
          <div style="margin-left:auto;display:flex;gap:8px;flex-wrap:wrap">
            <button class="nx-btn" data-copyaddr>${ico('copy')}Копировать адрес</button>
            ${D.authRequired ? `<a class="nx-btn" href="/logout">${ico('out')}Выйти</a>` : ''}
          </div>
        </div>
        <div class="srv-grid" id="srvGrid"><p class="empty">Загрузка сведений о сервере…</p></div>
        <div class="thanks-card glass">${ico('heart')}<span>Спасибо, что используете Nexora Media!</span></div>`;
      loadServerAbout();
      ABOUT.timer = setInterval(() => {
        if (state.view === 'settings' && state.sub === 'about') loadServerAbout();
      }, 5000);
    }
  }

  function fmtUptime(sec) {
    sec = Math.max(0, Math.floor(Number(sec) || 0));
    const d = Math.floor(sec / 86400), h = Math.floor((sec % 86400) / 3600), m = Math.floor((sec % 3600) / 60), s = sec % 60;
    const parts = [];
    if (d) parts.push(`${d} д`);
    if (h || d) parts.push(`${h} ч`);
    parts.push(`${m} мин ${s} с`);
    return parts.join(' ');
  }
  function srvKv(k, v) {
    return `<div class="srv-kv"><span>${esc(k)}</span><b>${esc(v == null || v === '' ? '—' : v)}</b></div>`;
  }
  function renderServerAboutAdmin(j) {
    const grid = byId('srvGrid');
    if (!grid || state.view !== 'settings' || state.sub !== 'about') return;
    const s = j.server || {}, dev = j.device || {}, w = j.wifi || {}, st = j.storage || {};
    const vCount = (D.stats && D.stats.videos != null) ? D.stats.videos : videos.length;
    const aCount = (D.stats && D.stats.audio != null) ? D.stats.audio : audios.length;
    const pCount = (D.stats && D.stats.photos != null) ? D.stats.photos : 0;
    if (byId('aboutVer') && s.version) byId('aboutVer').textContent = s.version;
    if (byId('aboutUpd')) byId('aboutUpd').textContent = `Обновлено в ${new Date().toLocaleTimeString('ru-RU')}`;
    const ifacesStr = (j.interfaces || []).map((x) => `${x.label}: ${x.ip}`).join(', ') || '—';
    grid.innerHTML = `
      <div class="srv-card glass">
        <h4>Сервер</h4>
        ${srvKv('Статус', state.online ? 'Активен' : 'Нет связи')}
        ${srvKv('Версия ПО', s.version || '1.0')}
        ${srvKv('Протокол и порт', `${String(s.protocol || 'http').toUpperCase()} · ${s.port || '—'}`)}
        ${srvKv('Адрес', s.address || D.address || location.host)}
        ${srvKv('Время работы', fmtUptime(s.uptimeSec))}
        ${srvKv('Сессии', s.activeSessions || 0)}
        ${srvKv('Устройства (онлайн / всего)', `${s.onlineDevicesCount || 0} / ${s.devicesCount || 0}`)}
        ${srvKv('Защита паролем', D.authRequired ? 'Включена' : 'Выключена')}
      </div>
      <div class="srv-card glass">
        <h4>Устройство</h4>
        ${srvKv('Модель', `Apple ${dev.model || 'iPhone'}`)}
        ${srvKv('Имя устройства', dev.device || '—')}
        ${srvKv('Плеер', 'AVPlayer (системный)')}
      </div>
      <div class="srv-card glass">
        <h4>Сеть Wi-Fi</h4>
        ${srvKv('IP Wi-Fi', w.ip || '—')}
        ${srvKv('Интерфейсы', ifacesStr)}
      </div>
      <div class="srv-card glass">
        <h4>Память и медиа</h4>
        ${srvKv('Диск занято / всего', st.total > 0 ? `${fmtSize(st.used)} / ${fmtSize(st.total)}` : '—')}
        ${srvKv('Свободно на диске', st.free > 0 ? fmtSize(st.free) : '—')}
        ${srvKv('Медиафайлы', st.mediaBytes > 0 ? fmtSize(st.mediaBytes) : '—')}
        ${srvKv('Библиотека', `${vCount} видео · ${aCount} аудио · ${pCount} фото`)}
      </div>`;
  }
  function renderServerAboutPublic(j) {
    const grid = byId('srvGrid');
    if (!grid || state.view !== 'settings' || state.sub !== 'about') return;
    const vCount = (D.stats && D.stats.videos != null) ? D.stats.videos : videos.length;
    const aCount = (D.stats && D.stats.audio != null) ? D.stats.audio : audios.length;
    const pCount = (D.stats && D.stats.photos != null) ? D.stats.photos : 0;
    const disk = j.disk || DISK || { total: 0, free: 0 };
    const mediaStr = j.mediaBytes > 0 ? fmtSize(j.mediaBytes) : '—';
    if (byId('aboutVer') && j.version) byId('aboutVer').textContent = j.version;
    if (byId('aboutUpd')) byId('aboutUpd').textContent = `Обновлено в ${new Date().toLocaleTimeString('ru-RU')}`;
    grid.innerHTML = `
      <div class="srv-card glass">
        <h4>Сервер</h4>
        ${srvKv('Wi-Fi сервер', state.online ? 'Активен' : 'Нет связи')}
        ${srvKv('Версия', j.version || D.version || '1.0')}
        ${srvKv('Протокол и порт', `${String(j.protocol || 'http').toUpperCase()} · ${j.port || D.port || '—'}`)}
        ${srvKv('Адрес сервера', D.address || location.host || '—')}
        ${srvKv('Время работы', fmtUptime(j.uptimeSec || 0))}
        ${srvKv('Устройств на сервере', j.devicesCount != null ? j.devicesCount : '—')}
        ${srvKv('Защита паролем', D.authRequired ? 'Включена' : 'Выключена')}
      </div>
      <div class="srv-card glass">
        <h4>Хранилище и медиа</h4>
        ${srvKv('Свободно / Всего', disk.total > 0 ? `${fmtSize(disk.free)} / ${fmtSize(disk.total)}` : '—')}
        ${srvKv('Память медиа', mediaStr)}
        ${srvKv('Видео', `${vCount} файлов`)}
        ${srvKv('Аудио', `${aCount} файлов`)}
        ${srvKv('Фото', `${pCount} шт.`)}
      </div>`;
  }
  function loadServerAbout() {
    if (isAdmin) {
      api('/api/server/info').then(renderServerAboutAdmin).catch(() => {
        api('/api/status').then(renderServerAboutPublic).catch(() => {});
      });
    } else {
      api('/api/status').then(renderServerAboutPublic).catch(() => {});
    }
  }

  /* ---------- УСТРОЙСТВА ---------- */
  function loadDevices() {
    api('/api/devices').then((j) => {
      if (state.view !== 'settings' || state.sub !== 'devices') return;
      const list = j.devices || [], now = j.now || Date.now();
      const cnt = byId('devCount');
      if (cnt) cnt.textContent = `Всего: ${list.length}, в сети: ${list.filter((d) => d.online).length}`;
      const el = byId('devs');
      if (!el) return;
      el.innerHTML = list.length ? list.map((d) => {
        const k = d.kind === 'pc' ? 'pc' : d.kind === 'tablet' ? 'tablet' : 'phone';
        const role = d.role === 'admin' ? '<span class="bdg adm">админ</span>' : '<span class="bdg usr">пользователь</span>';
        const time = d.online ? `На сайте: ${fmtDur((now - (d.sessionStart || now)) / 1000)}` : `Был в сети: ${fmtDT(d.lastSeen)}`;
        const btn = (isAdmin && !d.me)
          ? `<button class="nx-btn ${d.blocked ? '' : 'danger'}" data-block="${esc(d.id)}" data-to="${d.blocked ? '0' : '1'}">${ico(d.blocked ? 'play' : 'ban')}${d.blocked ? 'Разблокировать' : 'Заблокировать'}</button>`
          : '';
        return `<div class="dev-card glass ${d.online ? 'on' : ''}">
          <div class="dev-ico">${ico(k)}<span class="dev-dot"></span></div>
          <div class="dev-meta">
            <b>${esc(d.name || 'Устройство')}${d.me ? '<span class="bdg me">это вы</span>' : ''}${d.blocked ? '<span class="bdg blk">заблокировано</span>' : ''}</b>
            <small>IP: ${esc(d.ip)} &bull; ${time} &bull; Вход: ${fmtDT(d.lastLogin)}</small>
            <small>Аккаунт: ${d.account ? esc(d.account) : 'без входа'} ${role}</small>
          </div>
          <div class="dev-act">${btn}</div>
        </div>`;
      }).join('') : '<p class="empty">Подключённых устройств нет</p>';
    }).catch(() => {
      const el = byId('devs');
      if (el) el.innerHTML = '<p class="empty">Не удалось загрузить список устройств</p>';
    });
  }

  /* ---------- УЧЁТНЫЕ ЗАПИСИ ---------- */
  function schedText(s) {
    if (!s || s.mode === 'off' || !(s.windows || []).length) return 'Вход в любое время';
    const w = s.windows.map((x) => {
      const d = (x.days && x.days.length && x.days.length < 7) ? x.days.map((i) => DAYN[i]).join(',') : 'каждый день';
      return `${d} ${x.from}–${x.to}`;
    }).join('; ');
    return (s.mode === 'allow' ? 'Вход только: ' : 'Вход запрещён: ') + w;
  }
  function updateBadges(n) {
    state.pendingRegs = n || 0;
    const mb = byId('menuBadge'), nd = byId('navSetDot');
    const show = isAdmin && state.pendingRegs > 0;
    if (mb) { mb.hidden = !show; mb.textContent = String(state.pendingRegs); }
    if (nd) nd.hidden = !show;
  }
  function loadAcc() {
    api('/api/accounts').then(renderAcc).catch(() => {
      const el = byId('accList');
      if (el) el.innerHTML = '<p class="empty">Не удалось загрузить учётные записи</p>';
    });
  }
  function renderAcc(j) {
    if (state.view !== 'settings' || state.sub !== 'accounts') return;
    ACC.list = j.accounts || [];
    ACC.reg = j.registrationOpen !== false;
    ACC.pend = j.pendingRegs || 0;
    if (j.me) { ME.id = j.me.id; ME.role = j.me.role; if (j.me.name) ME.name = j.me.name; isAdmin = ME.role === 'admin'; }
    updateBadges(ACC.pend);
    byId('accMe').textContent = `Вы: ${ME.name || ''} · ${isAdmin ? 'администратор' : 'пользователь'}`;
    byId('accNew').style.display = isAdmin ? '' : 'none';
    byId('regBar').style.display = isAdmin ? '' : 'none';
    byId('regSw').setAttribute('aria-checked', String(ACC.reg));

    const mine = ACC.list.find((a) => a.id === ME.id);
    let ban = '';
    if (mine && mine.passwordDefault) {
      ban += `<div class="warnbox">${ico('shield')}<span>Вы используете стандартный пароль. Смените его кнопкой «Логин и пароль».${isAdmin ? ' Пока пароль администратора стандартный, управление аккаунтами, блокировка устройств и одобрение заявок недоступны.' : ''}</span></div>`;
    }
    if (isAdmin && ACC.pend > 0) {
      ban += `<div class="warnbox">${ico('mail')}<span>Заявок на регистрацию: ${ACC.pend}. Одобрить или отклонить их можно в разделе «Письмо».</span><button class="nx-btn" data-subjump="mail:__req">Открыть</button></div>`;
    }
    byId('accBanner').innerHTML = ban;
    if (ACC.open) return;

    byId('accList').innerHTML = ACC.list.map((a) => {
      const me = a.id === ME.id, canCred = isAdmin || me, canLim = isAdmin && a.role !== 'admin', canDel = isAdmin && a.deletable;
      const left = a.limitMin > 0 ? ((a.remainingSec || 0) <= 0 ? 'лимит исчерпан' : fmtDur(a.remainingSec)) : 'без ограничений';
      return `<div>
        <div class="dev-card glass ${a.online ? 'on' : ''}">
          <div class="dev-ico">${ico(a.role === 'admin' ? 'shield' : 'user')}<span class="dev-dot"></span></div>
          <div class="dev-meta">
            <b>${esc(a.name)} ${a.role === 'admin' ? '<span class="bdg adm">администратор</span>' : '<span class="bdg usr">пользователь</span>'}${me ? '<span class="bdg me">это вы</span>' : ''}${a.passwordDefault ? '<span class="bdg blk">стандартный пароль</span>' : ''}</b>
            <small>${a.online ? `В сети · сессий: ${a.sessions || 1}` : 'Не в сети'}${a.lastLogin ? ` · последний вход: ${fmtDT(a.lastLogin)}` : ''}</small>
            ${a.role === 'admin' ? '' : `<small>Сегодня: ${fmtDur(a.usedToday || 0)} · Осталось: ${left} · ${esc(schedText(a.schedule))}</small><small>Секретный вопрос: ${a.hasSecretQuestion ? esc(a.secretQuestion || 'задан') : 'не задан (восстановление отключено)'}</small>`}
          </div>
          <div class="dev-act">
            ${canCred ? `<button class="nx-btn" data-accedit="${esc(a.id)}">${ico('edit')}Логин и пароль</button>` : ''}
            ${canLim ? `<button class="nx-btn" data-acclim="${esc(a.id)}">${ico('clock')}Ограничения</button>` : ''}
            ${canDel ? `<button class="nx-btn danger" data-accdel="${esc(a.id)}">${ico('trash')}Удалить</button>` : ''}
          </div>
        </div>
        <div class="acc-panel glass" id="ap-${esc(a.id)}"></div>
      </div>`;
    }).join('');
  }
  function closeAccPanel() {
    if (ACC.open) {
      const p = byId('ap-' + ACC.open.id);
      if (p) { p.classList.remove('open'); p.innerHTML = ''; }
    }
    ACC.open = null;
    ACC.cb = null;
  }
  function openAccPanel(id, type, title, hint, body, ok, cb) {
    if (ACC.open && ACC.open.id === id && ACC.open.type === type) { closeAccPanel(); return null; }
    closeAccPanel();
    const p = byId('ap-' + id);
    if (!p) return null;
    ACC.open = { id, type };
    ACC.cb = cb;
    p.innerHTML = `<div class="acc-form">
      <h4>${esc(title)}</h4>
      ${hint ? `<p class="nx-note">${esc(hint)}</p>` : ''}
      ${body}
      <div class="acc-err" id="apErr"></div>
      <div style="display:flex;justify-content:flex-end;gap:10px">
        <button class="nx-btn" data-apcancel type="button">Отмена</button>
        <button class="nx-btn primary" data-apsave type="button">${esc(ok || 'Сохранить')}</button>
      </div>
    </div>`;
    p.classList.add('open');
    return p;
  }
  const SECRET_QS = [
    'Девичья фамилия матери',
    'Кличка первого питомца',
    'Город рождения',
    'Любимая книга',
  ];
  function secretSelectHtml(selId, cusId, curQ) {
    const isCustom = curQ && !SECRET_QS.includes(curQ);
    const opts = ['<option value="">Не менять секретный вопрос</option>']
      .concat(SECRET_QS.map((q) => `<option value="${esc(q)}"${curQ === q ? ' selected' : ''}>${esc(q)}</option>`))
      .concat([`<option value="__custom"${isCustom ? ' selected' : ''}>Свой вопрос…</option>`])
      .join('');
    return `<select class="nx-input" id="${selId}">${opts}</select>
      <input class="nx-input" id="${cusId}" placeholder="Введите свой секретный вопрос" value="${isCustom ? esc(curQ) : ''}" style="display:${isCustom ? '' : 'none'}" maxlength="120" autocomplete="off">`;
  }
  function bindSecretSelect(p, selId, cusId) {
    const sel = byId(selId), cus = byId(cusId);
    if (!sel || !cus) return;
    sel.onchange = () => {
      cus.style.display = sel.value === '__custom' ? '' : 'none';
      if (sel.value === '__custom') cus.focus();
    };
  }
  function readSecretPair(selId, cusId, ansId, ans2Id) {
    const sel = byId(selId), cus = byId(cusId), a1 = byId(ansId), a2 = byId(ans2Id);
    if (!sel || !a1 || !a2) return { active: false };
    const q = sel.value === '__custom' ? (cus ? cus.value.trim() : '') : sel.value;
    const ans = a1.value.trim(), ans2 = a2.value.trim();
    const anyTyped = !!(sel.value && (sel.value !== (sel.dataset.initial || '') || ans || ans2)) || !!(ans || ans2);
    if (!anyTyped) return { active: false };
    if (!q || q.length < 3) return { error: 'Укажите секретный вопрос (от 3 символов)' };
    if (!ans || ans.replace(/\s+/g, ' ').length < 3) return { error: 'Ответ на секретный вопрос — минимум 3 символа' };
    if (ans.toLowerCase().replace(/\s+/g, ' ') !== ans2.toLowerCase().replace(/\s+/g, ' ')) return { error: 'Ответы на секретный вопрос не совпадают' };
    return { active: true, question: q, answer: ans };
  }
  function accCredPanel(a) {
    const me = a.id === ME.id;
    const isRegUser = a.role !== 'admin';
    const curPh = me ? 'Текущий пароль' : (isAdmin ? 'Ваш пароль администратора или текущий пароль' : 'Текущий пароль');
    const secHtml = isRegUser
      ? `<label>Восстановление пароля (секретный вопрос)</label>
         ${secretSelectHtml('fSecSel', 'fSecCustom', a.secretQuestion || '')}
         <input class="nx-input" id="fSecA" type="password" placeholder="Новый ответ (пусто = не менять, мин. 3 симв.)" autocomplete="off">
         <input class="nx-input" id="fSecA2" type="password" placeholder="Повторите ответ" autocomplete="off">`
      : '';
    const p = openAccPanel(
      a.id, 'cred', `Логин и пароль: ${a.name}`,
      a.passwordDefault ? 'Пароль ещё не менялся: введите стандартный пароль из приложения.' : 'Введите текущий пароль для подтверждения.',
      `<input class="nx-input" id="fCur" type="password" placeholder="${esc(curPh)}" autocomplete="off">
       <input class="nx-input" id="fLogin" placeholder="Новый логин" value="${esc(a.name)}" autocomplete="off" autocapitalize="none" spellcheck="false">
       <input class="nx-input" id="fNew" type="password" placeholder="Новый пароль (пусто = не менять)" autocomplete="new-password">
       <input class="nx-input" id="fNew2" type="password" placeholder="Повторите новый пароль" autocomplete="new-password">
       ${secHtml}`,
      'Сохранить',
      (done, fail) => {
        const c = byId('fCur').value, l = byId('fLogin').value.trim(), pass = byId('fNew').value, p2 = byId('fNew2').value;
        if (!c) { fail('Введите текущий пароль'); return; }
        if (!/^[A-Za-z0-9._-]{3,32}$/.test(l)) { fail('Логин: 3–32 символа (буквы, цифры, . _ -)'); return; }
        if (pass && pass !== p2) { fail('Новые пароли не совпадают'); return; }
        const sec = isRegUser ? readSecretPair('fSecSel', 'fSecCustom', 'fSecA', 'fSecA2') : { active: false };
        if (sec.error) { fail(sec.error); return; }
        if (l === a.name && !pass && !sec.active) { fail('Ничего не изменено'); return; }
        const payload = { id: a.id, currentPassword: c, newLogin: l !== a.name ? l : null, newPassword: pass || null };
        if (sec.active) { payload.secretQuestion = sec.question; payload.secretAnswer = sec.answer; }
        post('/api/accounts/update', payload)
          .then((r) => { if (me && r && r.name) ME.name = r.name; toast('Данные сохранены'); done(); })
          .catch((e) => fail(opErr(e)));
      }
    );
    if (p && isRegUser) {
      const sel = byId('fSecSel');
      if (sel) sel.dataset.initial = sel.value;
      bindSecretSelect(p, 'fSecSel', 'fSecCustom');
    }
  }
  function accCreatePanel() {
    const p = openAccPanel(
      'create', 'create', 'Новая учётная запись',
      'Пользователь сразу сможет войти. Права: только просмотр и скачивание.',
      `<input class="nx-input" id="cLogin" placeholder="Логин (3–32 символа)" autocomplete="off" autocapitalize="none" spellcheck="false">
       <input class="nx-input" id="cPass" type="password" placeholder="Пароль (от 4 символов)" autocomplete="new-password">
       <input class="nx-input" id="cPass2" type="password" placeholder="Повторите пароль" autocomplete="new-password">
       <label>Секретный вопрос для сброса пароля (необязательно)</label>
       ${secretSelectHtml('cSecSel', 'cSecCustom', '')}
       <input class="nx-input" id="cSecA" type="password" placeholder="Ответ на секретный вопрос (от 3 символов)" autocomplete="off">
       <input class="nx-input" id="cSecA2" type="password" placeholder="Повторите ответ" autocomplete="off">`,
      'Создать',
      (done, fail) => {
        const l = byId('cLogin').value.trim(), pass = byId('cPass').value, p2 = byId('cPass2').value;
        if (!/^[A-Za-z0-9._-]{3,32}$/.test(l)) { fail('Логин: 3–32 символа (буквы, цифры, . _ -)'); return; }
        if (pass.length < 4) { fail('Пароль слишком короткий'); return; }
        if (pass !== p2) { fail('Пароли не совпадают'); return; }
        const sec = readSecretPair('cSecSel', 'cSecCustom', 'cSecA', 'cSecA2');
        if (sec.error) { fail(sec.error); return; }
        const payload = { name: l, password: pass };
        if (sec.active) { payload.secretQuestion = sec.question; payload.secretAnswer = sec.answer; }
        post('/api/accounts/create', payload).then(() => { toast('Учётная запись создана'); done(); }).catch((e) => fail(opErr(e)));
      }
    );
    if (p) bindSecretSelect(p, 'cSecSel', 'cSecCustom');
  }
  function winRowHtml(w) {
    const days = [1, 2, 3, 4, 5, 6, 0].map((d) => {
      const on = !w.days || !w.days.length || w.days.includes(d);
      return `<button class="dchip ${on ? 'on' : ''}" data-d="${d}" type="button">${DAYN[d]}</button>`;
    }).join('');
    return `<div class="win-row"><div class="days">${days}</div>
      <input class="nx-input" type="time" value="${esc(w.from || '08:00')}">
      <span>–</span>
      <input class="nx-input" type="time" value="${esc(w.to || '22:00')}">
      <button class="nx-btn" data-rw type="button">${ico('close')}</button></div>`;
  }
  function accLimitPanel(a) {
    const sc = a.schedule || { mode: 'off', windows: [] };
    let mode = sc.mode || 'off';
    const p = openAccPanel(
      a.id, 'lim', `Ограничения: ${a.name}`,
      'Действуют по времени телефона. Если конец раньше начала — интервал переходит через полночь.',
      `<label>Лимит времени в день, минут (0 = без лимита)</label>
       <input class="nx-input" id="fLim" type="number" min="0" max="1440" value="${a.limitMin || 0}">
       <label>Когда можно входить</label>
       <div class="seg"><button class="segb" data-lm="off" type="button">В любое время</button><button class="segb" data-lm="allow" type="button">Только в интервалы</button><button class="segb" data-lm="deny" type="button">Запретить интервалы</button></div>
       <div id="fWin" style="display:flex;flex-direction:column;gap:8px"></div>
       <button class="nx-btn" id="fAddWin" type="button" style="align-self:flex-start">+ Добавить интервал</button>`,
      'Сохранить',
      (done, fail) => {
        const lim = parseInt(byId('fLim').value, 10) || 0;
        if (lim < 0 || lim > 1440) { fail('Лимит: от 0 до 1440 минут'); return; }
        const wins = [];
        if (mode !== 'off') {
          const rows = $$('#fWin .win-row');
          for (const row of rows) {
            const ds = $$('.dchip.on', row).map((c) => parseInt(c.dataset.d, 10));
            const ts = $$('input', row), f = ts[0].value, t = ts[1].value;
            if (!f || !t || f === t) { fail('Укажите время начала и конца'); return; }
            wins.push({ days: ds.length ? ds : [0, 1, 2, 3, 4, 5, 6], from: f, to: t });
          }
          if (!wins.length) { fail('Добавьте хотя бы один интервал'); return; }
        }
        post('/api/accounts/limits', { id: a.id, limitMin: lim, schedule: { mode, windows: wins } })
          .then(() => { toast('Ограничения сохранены'); done(); })
          .catch((e) => fail(opErr(e)));
      }
    );
    if (!p) return;
    const paint = () => {
      $$('[data-lm]', p).forEach((b) => b.classList.toggle('on', b.dataset.lm === mode));
      byId('fWin').style.display = byId('fAddWin').style.display = mode === 'off' ? 'none' : 'flex';
    };
    byId('fWin').innerHTML = (sc.windows || []).map(winRowHtml).join('');
    paint();
    p.onclick = (e) => {
      const m = e.target.closest('[data-lm]');
      if (m) {
        mode = m.dataset.lm;
        if (mode !== 'off' && !byId('fWin').children.length) byId('fWin').innerHTML = winRowHtml({ days: [1, 2, 3, 4, 5], from: '08:00', to: '22:00' });
        paint();
        return;
      }
      const d = e.target.closest('.dchip');
      if (d) { d.classList.toggle('on'); return; }
      const r = e.target.closest('[data-rw]');
      if (r) { r.closest('.win-row')?.remove(); return; }
      if (e.target.closest('#fAddWin')) byId('fWin').insertAdjacentHTML('beforeend', winRowHtml({ days: [1, 2, 3, 4, 5, 6, 0], from: '08:00', to: '22:00' }));
    };
  }

  /* ---------- ПИСЬМО (чат и заявки) ---------- */
  function startMail() {
    clearInterval(MAIL.timer);
    loadPeers();
    MAIL.tick = 0;
    MAIL.timer = setInterval(() => {
      if (state.view !== 'settings' || state.sub !== 'mail') { clearInterval(MAIL.timer); return; }
      MAIL.tick++;
      if (MAIL.tick % 3 === 0) loadPeers();
      if (MAIL.peer === '__req') loadRegs();
      else if (MAIL.peer) loadMsgs();
    }, 2500);
  }
  function loadPeers() {
    api('/api/mail/peers').then((j) => {
      if (state.view !== 'settings' || state.sub !== 'mail') return;
      MAIL.peers = j.peers || [];
      MAIL.me = j.me || {};
      updateBadges(j.pendingRegs || 0);
      if (byId('mName')) byId('mName').textContent = MAIL.me.name || 'Моё имя';
      renderPeers();
      if (MAIL.peer === '__req') openReq();
    }).catch(() => {
      const el = byId('mThreads');
      if (el) el.innerHTML = '<p class="empty">Не удалось загрузить список</p>';
    });
  }
  function renderPeers() {
    const el = byId('mThreads');
    if (!el) return;
    const req = isAdmin
      ? `<button class="mt ${MAIL.peer === '__req' ? 'on' : ''}" data-mreq><div class="av on">${ico('user')}<i></i></div><div class="tx"><b>Заявки на регистрацию</b><small>${state.pendingRegs ? `Ожидают: ${state.pendingRegs}` : 'Нет новых заявок'}</small></div>${state.pendingRegs ? `<span class="un">${state.pendingRegs}</span>` : ''}</button>`
      : '';
    const peersHtml = MAIL.peers.length ? MAIL.peers.map((p) => {
      const k = p.kind === 'pc' ? 'pc' : p.kind === 'tablet' ? 'tablet' : 'phone';
      const last = p.last ? (p.last.kind === 'voice' ? 'Голосовое сообщение' : p.last.kind === 'file' ? 'Файл' : (p.last.preview || '')) : 'Нет сообщений';
      return `<button class="mt ${MAIL.peer === p.id ? 'on' : ''}" data-mpeer="${esc(p.id)}"><div class="av ${p.online ? 'on' : ''}">${ico(k)}<i></i></div><div class="tx"><b>${esc(p.name)}</b><small>${esc(last)}</small></div>${p.unread ? `<span class="un">${p.unread}</span>` : ''}</button>`;
    }).join('') : '<p class="empty">Других устройств пока нет</p>';
    el.innerHTML = req + peersHtml;
  }
  function openPeer(id) {
    MAIL.peer = id; MAIL.lastId = 0;
    byId('mComp').style.display = '';
    byId('mMsgs').innerHTML = '';
    const p = MAIL.peers.find((x) => x.id === id) || {};
    byId('mTitle').textContent = p.name || 'Собеседник';
    byId('mSub').textContent = p.online ? 'в сети' : 'не в сети';
    renderPeers();
    loadMsgs(true);
    post('/api/mail/read', { peer: id }).catch(() => {});
  }
  function openReq() {
    MAIL.peer = '__req'; MAIL.lastId = 0;
    byId('mTitle').textContent = 'Заявки на регистрацию';
    byId('mSub').textContent = 'Одобряет администратор';
    byId('mProg').textContent = '';
    byId('mComp').style.display = 'none';
    byId('mMsgs').innerHTML = '';
    renderPeers();
    loadRegs();
  }
  function loadRegs() {
    api('/api/registrations').then((j) => {
      if (state.view !== 'settings' || state.sub !== 'mail' || MAIL.peer !== '__req') return;
      const list = j.requests || [];
      updateBadges(list.length);
      byId('mMsgs').innerHTML = list.length ? list.map((r) => `
        <div class="dev-card glass">
          <div class="dev-ico">${ico('user')}</div>
          <div class="dev-meta"><b>${esc(r.login)} <span class="bdg usr">ожидает</span></b><small>Устройство: ${esc(r.name || 'неизвестно')} · IP: ${esc(r.ip || '')} · ${fmtDT(r.t)}</small></div>
          <div class="dev-act"><button class="nx-btn primary" data-regok="${esc(r.id)}">Одобрить</button><button class="nx-btn danger" data-regno="${esc(r.id)}">Отклонить</button></div>
        </div>`).join('') : '<p class="empty">Новых заявок нет</p>';
    }).catch((e) => {
      const box = byId('mMsgs');
      if (box) box.innerHTML = `<p class="empty">${esc(opErr(e))}</p>`;
    });
  }
  function msgHtml(m) {
    let body = '', f = m.file || {};
    if (m.kind === 'voice') body = `<audio controls preload="none" src="/api/mail/file?id=${encodeURIComponent(f.id)}"></audio>${f.dur ? `<small class="mt2" style="margin:0">${fmtDur(f.dur)}</small>` : ''}`;
    else if (m.kind === 'file') body = `<a class="mfile" href="/api/mail/file?id=${encodeURIComponent(f.id)}&dl=1" download="${esc(f.name)}">${ico('file')}<span><b>${esc(f.name)}</b><small>${fmtSize(f.size)}</small></span>${ico('dl')}</a>`;
    if (m.kind === 'text' || m.text) body += `<span>${esc(m.text).replace(/\n/g, '<br>')}</span>`;
    return `<div class="mb ${m.mine ? 'me' : ''}" data-mid="${m.id}">${body}<small class="mt2">${fmtDT(m.t)}${m.mine ? (m.read ? ' · прочитано' : ' · отправлено') : ''}${(m.mine || isAdmin) ? ` <a data-mdel="${m.id}">удалить</a>` : ''}</small></div>`;
  }
  function loadMsgs(first) {
    const peer = MAIL.peer;
    if (!peer || peer === '__req') return;
    api(`/api/mail/messages?peer=${encodeURIComponent(peer)}&after=${MAIL.lastId}`).then((j) => {
      if (peer !== MAIL.peer || state.view !== 'settings' || state.sub !== 'mail') return;
      const box = byId('mMsgs'), list = j.messages || [];
      if (!box) return;
      const near = (box.scrollHeight - box.scrollTop - box.clientHeight) < 60;
      if (list.length) {
        if (first) box.innerHTML = '';
        box.insertAdjacentHTML('beforeend', list.map(msgHtml).join(''));
        list.forEach((m) => { if (m.id > MAIL.lastId) MAIL.lastId = m.id; });
        if (first || near) box.scrollTop = box.scrollHeight;
        if (!first && list.some((m) => !m.mine)) post('/api/mail/read', { peer }).catch(() => {});
      } else if (first) {
        box.innerHTML = '<p class="empty">Сообщений пока нет. Напишите первым.</p>';
      }
      (j.deleted || []).forEach((id) => box.querySelector(`[data-mid="${id}"]`)?.remove());
    }).catch(() => {});
  }
  function mailUpload(blob, name, mime, dur) {
    return new Promise((res, rej) => {
      const x = new XMLHttpRequest();
      x.open('POST', `/api/mail/upload?name=${encodeURIComponent(name)}&mime=${encodeURIComponent(mime || '')}&dur=${dur || 0}`);
      x.setRequestHeader('X-Nexora', '1');
      x.upload.onprogress = (e) => { if (e.lengthComputable && byId('mProg')) byId('mProg').textContent = `Отправка: ${Math.round(e.loaded * 100 / e.total)}%`; };
      x.onload = () => {
        let j = {}; try { j = JSON.parse(x.responseText); } catch (_) {}
        if (x.status >= 200 && x.status < 300) res(j);
        else { const e = new Error(j.error || ('HTTP ' + x.status)); e.code = j.error; rej(e); }
      };
      x.onerror = () => rej(new Error('net'));
      x.send(blob);
    });
  }
  function sendBlob(blob, name, mime, dur, kind) {
    if (!MAIL.peer || MAIL.peer === '__req') { toast('Выберите собеседника'); return; }
    if (blob.size > 12 * 1024 * 1024) { toast('Файл слишком большой (до 12 МБ)'); return; }
    byId('mProg').textContent = 'Отправка…';
    mailUpload(blob, name, mime, dur)
      .then((r) => post('/api/mail/send', { to: MAIL.peer, kind, fileId: r.fileId, text: '' }))
      .then(() => { if (byId('mProg')) byId('mProg').textContent = ''; loadMsgs(); })
      .catch((e) => {
        if (byId('mProg')) byId('mProg').textContent = '';
        toast(e && e.code === 'too_large' ? 'Файл слишком большой' : e && e.code === 'quota' ? 'Хранилище письма заполнено' : 'Не удалось отправить');
      });
  }
  function bindMailEvents() {
    const sendText = () => {
      const inp = byId('mText'), t = inp.value.trim();
      if (!MAIL.peer || MAIL.peer === '__req') { toast('Выберите собеседника'); return; }
      if (!t) return;
      inp.value = '';
      post('/api/mail/send', { to: MAIL.peer, kind: 'text', text: t }).then(() => loadMsgs()).catch((e) => {
        inp.value = t;
        toast(e && e.code === 'blocked' ? 'Устройство заблокировано' : 'Не удалось отправить');
      });
    };
    byId('mSend').onclick = sendText;
    byId('mText').onkeydown = (e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); sendText(); } };
    byId('mAttach').onclick = () => { if (!MAIL.peer || MAIL.peer === '__req') { toast('Выберите собеседника'); return; } byId('mFile').click(); };
    byId('mFile').onchange = function () {
      const f = this.files && this.files[0];
      this.value = '';
      if (f) sendBlob(f, f.name, f.type || 'application/octet-stream', 0, 'file');
    };
    byId('mName').onclick = () => {
      dlg({ title: 'Ваше имя в письме', text: 'Так вас увидят другие пользователи сервера.', input: MAIL.me.name || '', ok: 'Сохранить' }, (v) => {
        v = (v || '').trim();
        if (v) post('/api/mail/profile', { name: v }).then(() => { toast('Имя сохранено'); loadPeers(); }).catch(() => toast('Не удалось сохранить имя'));
      });
    };
  }

  /* ---------- плеер (видео, аудио, фото) ---------- */
  const dlgPlayer = byId('player'), pBody = byId('pBody');
  const PVW = { list: null, idx: 0 };
  function openMedia(opts) {
    byId('pTitle').textContent = opts.title || '';
    byId('pMeta').textContent = opts.meta || '';
    const prev = byId('pPrev'), next = byId('pNext'), fs = byId('pFs'), dl = byId('pDl');
    const isList = !!(PVW.list && PVW.list.length > 1);
    prev.hidden = !isList;
    next.hidden = !isList;
    fs.hidden = opts.kind === 'audio';
    if (opts.dl) { dl.hidden = false; dl.href = opts.dl; dl.setAttribute('download', opts.name || ''); }
    else dl.hidden = true;
    dlgPlayer.classList.remove('full');
    pBody.innerHTML = opts.html;
    if (!dlgPlayer.open) dlgPlayer.showModal();
    const m = $('video,audio', pBody);
    if (m && state.settings.autoplay) m.play().catch(() => {});
  }
  function closePlayer() {
    const m = $('video,audio', pBody);
    if (m) m.pause();
    dlgPlayer.classList.remove('full');
    if (dlgPlayer.open) dlgPlayer.close();
    pBody.innerHTML = '';
    PVW.list = null;
  }
  function playVideo(id) {
    const v = videos.find((x) => x.id === String(id));
    if (!v) return;
    PVW.list = null;
    openMedia({
      kind: 'video', title: v.title, name: v.name, meta: `${v.fmt}${v.size ? ' • ' + v.size : ''} • ${v.dur}`,
      dl: v.dl, html: `<video controls playsinline src="${esc(v.src)}"></video>`,
    });
  }
  function playAudio(id) {
    const a = audios.find((x) => x.id === String(id));
    if (!a) return;
    PVW.list = null;
    openMedia({
      kind: 'audio', title: a.title, name: a.name, meta: a.art,
      dl: a.dl, html: `<div class="art" style="background:linear-gradient(135deg,#43d95a,#0d6e8f)">${ico('note')}</div><audio controls src="${esc(a.src)}"></audio>`,
    });
  }
  function openPhoto(idx) {
    PVW.list = PH.items;
    PVW.idx = idx;
    const f = PH.items[idx];
    if (!f) return;
    const u = `/photo?id=${encodeURIComponent(f.id)}`;
    openMedia({
      kind: 'photo', title: f.name, name: f.name, meta: f.size ? fmtSize(f.size) : 'Фото',
      dl: `${u}&dl=1`, html: `<img alt="${esc(f.name)}" src="${u}">`,
    });
  }
  byId('pClose').onclick = closePlayer;
  byId('pPrev').onclick = () => { if (PVW.list && PVW.list.length) openPhoto((PVW.idx - 1 + PVW.list.length) % PVW.list.length); };
  byId('pNext').onclick = () => { if (PVW.list && PVW.list.length) openPhoto((PVW.idx + 1) % PVW.list.length); };
  byId('pFs').onclick = () => dlgPlayer.classList.toggle('full');
  dlgPlayer.addEventListener('click', (e) => { if (e.target === dlgPlayer) closePlayer(); });
  dlgPlayer.addEventListener('cancel', () => setTimeout(() => { pBody.innerHTML = ''; PVW.list = null; }, 0));

  /* ---------- рендер и навигация ---------- */
  const main = byId('main'), app = byId('app');
  function render() {
    app.dataset.view = state.view;
    $$('.nav').forEach((n) => n.classList.toggle('active', n.dataset.view === state.view));
    main.innerHTML = `<div class="${state.settings.anim ? 'view-in' : ''}">${views[state.view]()}</div>`;
    observeLazy(main);
    if (state.view === 'home') countUp();
    if (state.view === 'photo') loadAlbums();
    if (state.view === 'settings') renderSettingsSub();
    else stopSubTimers();
  }
  function go(v, sub) {
    const allowed = ['home', 'video', 'audio', 'photo', 'settings'];
    if (!allowed.includes(v)) v = 'home';
    state.view = v;
    if (sub) state.sub = sub;
    state.q = '';
    byId('search').value = '';
    const h = v === 'settings' ? `#settings/${state.sub}` : `#${v}`;
    if (location.hash !== h) history.replaceState(null, '', h);
    render();
    main.scrollTo({ top: 0, behavior: 'smooth' });
  }
  function countUp() {
    $$('[data-count]').forEach((el) => {
      const n = +el.dataset.count, t0 = performance.now();
      if (!state.settings.anim) { el.textContent = String(n); return; }
      const step = (t) => {
        const k = Math.min((t - t0) / 800, 1);
        el.textContent = String(Math.round(n * (1 - Math.pow(1 - k, 3))));
        if (k < 1) requestAnimationFrame(step);
      };
      requestAnimationFrame(step);
    });
  }

  /* ---------- хранилище и состояние сервера ---------- */
  function storage() {
    const mediaBytes = (D.stats && D.stats.storageBytes != null) ? D.stats.storageBytes : 0;
    let total = 0, used = 0, free = 0;
    if (DISK && DISK.total > 0) {
      total = DISK.total;
      free = Math.max(0, Math.min(total, DISK.free));
      used = Math.max(0, total - free);
    }
    const pct = total > 0 ? Math.min(100, used / total * 100) : 0;
    byId('usedTxt').textContent = total > 0 ? fmtSize(mediaBytes > 0 ? mediaBytes : used) : '—';
    byId('totalTxt').textContent = total > 0 ? fmtSize(total) : '—';
    byId('pctTxt').textContent = total > 0 ? `${pct.toFixed(1)}%` : '—';
    byId('freeTxt').textContent = total > 0 ? fmtSize(free) : '—';
    requestAnimationFrame(() => setTimeout(() => {
      byId('barFill').style.width = `${pct}%`;
      byId('ringFg').style.strokeDashoffset = 326.7 * (1 - pct / 100);
    }, 120));
  }
  function setOnline(on) {
    state.online = on;
    byId('status').classList.toggle('off', !on);
    byId('statusTxt').textContent = on ? 'Сервер онлайн' : 'Нет связи';
    byId('popAddr').textContent = D.address || location.host || '—';
    if (!on) byId('popSig').textContent = 'Нет сигнала';
  }
  let failCount = 0;
  function pollStatus() {
    fetch('/api/status', { credentials: 'same-origin', cache: 'no-store' }).then((r) => {
      if (r.status === 401) { location.replace('/'); return null; }
      return r.json();
    }).then((j) => {
      if (!j || lockCheck(j)) return;
      failCount = 0;
      setOnline(true);
      if (j.disk) { DISK = j.disk; storage(); }
      if (isAdmin && typeof j.pendingRegs === 'number') updateBadges(j.pendingRegs);
    }).catch(() => {
      failCount++;
      if (failCount >= 2) setOnline(false);
    });
  }

  /* ---------- глобальные клики и события ---------- */
  document.addEventListener('click', (e) => {
    const t = e.target;
    let el;
    if (!t.closest('#status')) byId('statusPop')?.classList.remove('show');
    if ((el = t.closest('.menu button'))) { menuAction(el.dataset.act, el.dataset.id); return; }
    $$('.menu').forEach((m) => m.remove());

    if ((el = t.closest('[data-more]'))) {
      e.stopPropagation();
      const v = videos.find((x) => x.id === el.dataset.more);
      el.insertAdjacentHTML('beforeend', `<div class="menu">
        <button data-act="play" data-id="${esc(el.dataset.more)}">Воспроизвести</button>
        ${v ? `<button data-act="dl" data-id="${esc(el.dataset.more)}">Скачать</button>` : ''}
        <button data-act="copy" data-id="${esc(el.dataset.more)}">Скопировать ссылку</button>
        <button data-act="info" data-id="${esc(el.dataset.more)}">Свойства</button>
      </div>`);
    } else if ((el = t.closest('[data-play]'))) playVideo(el.dataset.play);
    else if ((el = t.closest('[data-go]'))) go(el.dataset.go);
    else if ((el = t.closest('.nav'))) go(el.dataset.view);
    else if ((el = t.closest('[data-audio]'))) playAudio(el.dataset.audio);
    else if ((el = t.closest('[data-album]'))) openAlbum(el.dataset.album, el.dataset.name);
    else if ((el = t.closest('[data-photo]'))) openPhoto(parseInt(el.dataset.photo, 10));
    else if ((el = t.closest('[data-act="albums"]'))) loadAlbums();
    else if ((el = t.closest('[data-sub]'))) {
      state.sub = el.dataset.sub;
      history.replaceState(null, '', `#settings/${state.sub}`);
      renderSettingsSub();
    } else if ((el = t.closest('[data-subjump]'))) {
      const [sub, peer] = el.dataset.subjump.split(':');
      state.sub = sub;
      if (peer) MAIL.peer = peer;
      renderSettingsSub();
    } else if ((el = t.closest('[data-set]'))) {
      const k = el.dataset.set;
      state.settings[k] = !state.settings[k];
      el.setAttribute('aria-checked', String(state.settings[k]));
      save();
    } else if (t.closest('[data-copyaddr]')) copyStr(D.address || location.href);
    else if ((el = t.closest('[data-block]'))) {
      const id = el.dataset.block, to = el.dataset.to === '1';
      const exec = () => post('/api/devices/block', { id, blocked: to }).then(() => { toast(to ? 'Устройство заблокировано' : 'Устройство разблокировано'); loadDevices(); }).catch((er) => toast(opErr(er)));
      if (to) dlg({ title: 'Заблокировать устройство?', text: 'Оно потеряет доступ к серверу, пока вы его не разблокируете.', ok: 'Заблокировать', danger: true }, exec);
      else exec();
    } else if ((el = t.closest('[data-accedit]'))) { const a = ACC.list.find((x) => x.id === el.dataset.accedit); if (a) accCredPanel(a); }
    else if ((el = t.closest('[data-acclim]'))) { const a = ACC.list.find((x) => x.id === el.dataset.acclim); if (a) accLimitPanel(a); }
    else if ((el = t.closest('[data-apcancel]'))) { closeAccPanel(); loadAcc(); }
    else if ((el = t.closest('[data-apsave]'))) {
      if (!ACC.cb) return;
      el.disabled = true;
      ACC.cb(() => { closeAccPanel(); loadAcc(); }, (msg) => { const e2 = byId('apErr'); if (e2) e2.textContent = msg; el.disabled = false; });
    } else if ((el = t.closest('[data-accdel]'))) {
      const id = el.dataset.accdel;
      if (DELARM.id !== id || Date.now() - DELARM.t > 3500) {
        DELARM = { id, t: Date.now() };
        el.textContent = 'Точно удалить?';
        setTimeout(() => { if (DELARM.id === id && el.parentNode) { el.innerHTML = `${ico('trash')}Удалить`; DELARM.id = ''; } }, 3500);
      } else {
        DELARM.id = '';
        post('/api/accounts/delete', { id }).then(() => { toast('Учётная запись удалена'); loadAcc(); }).catch((er) => toast(opErr(er)));
      }
    } else if ((el = t.closest('[data-mpeer]'))) openPeer(el.dataset.mpeer);
    else if (t.closest('[data-mreq]')) openReq();
    else if ((el = t.closest('[data-regok]'))) post('/api/registrations/decide', { id: el.dataset.regok, approve: true }).then(() => { toast('Учётная запись активирована'); loadRegs(); loadPeers(); }).catch((er) => toast(opErr(er)));
    else if ((el = t.closest('[data-regno]'))) post('/api/registrations/decide', { id: el.dataset.regno, approve: false }).then(() => { toast('Заявка отклонена'); loadRegs(); loadPeers(); }).catch((er) => toast(opErr(er)));
    else if ((el = t.closest('[data-mdel]'))) {
      const mid = el.dataset.mdel;
      dlg({ title: 'Удалить сообщение?', text: 'Оно исчезнет у обоих участников.', ok: 'Удалить', danger: true }, () => {
        post('/api/mail/delete', { id: Number(mid) }).then(() => document.querySelector(`#mMsgs [data-mid="${mid}"]`)?.remove()).catch((er) => toast(opErr(er)));
      });
    } else if (t.closest('#menuBtn')) {
      if (isAdmin && state.pendingRegs > 0) { MAIL.peer = '__req'; go('settings', 'mail'); }
      else go('settings');
    } else if (t.closest('#status')) {
      byId('statusPop')?.classList.toggle('show');
    }
  });

  document.addEventListener('keydown', (e) => {
    if ((e.key === 'Enter' || e.key === ' ') && e.target.matches('.row[data-play]')) { e.preventDefault(); playVideo(e.target.dataset.play); }
    if ((e.key === 'Enter' || e.key === ' ') && e.target.matches('.track[data-audio]')) { e.preventDefault(); playAudio(e.target.dataset.audio); }
  });
  document.addEventListener('change', (e) => {
    if (e.target.matches('[data-lang]')) { state.settings.lang = e.target.value; save(); applyLang(); toast('Язык сохранён'); }
  });
  document.addEventListener('fullscreenchange', () => { const sw = byId('fsSw'); if (sw) sw.setAttribute('aria-checked', String(!!fsElem())); });

  byId('search').addEventListener('input', (e) => {
    state.q = e.target.value.trim().toLowerCase();
    if (state.q && state.view === 'home') state.view = 'video';
    if (state.view === 'photo') { PH.album ? openAlbum(PH.album, PH.name) : loadAlbums(); return; }
    if (state.view !== 'settings') render();
  });

  function menuAction(act, id) {
    $$('.menu').forEach((m) => m.remove());
    const v = videos.find((x) => x.id === id);
    if (!v) return;
    if (act === 'play') playVideo(id);
    if (act === 'dl') { const a = document.createElement('a'); a.href = v.dl; a.download = v.name; a.click(); }
    if (act === 'copy') copyStr(new URL(v.src, location.href).href);
    if (act === 'info') toast(`${v.title} — ${v.fmt}${v.size ? ', ' + v.size : ''}, ${v.dur}`);
  }

  /* ---------- адаптация сцены 1600x900 к реальному экрану ---------- */
  let rotated = false, curScale = 1, suppressClick = 0, fitFrame = 0;

  function fit() {
    const root = document.documentElement;
    const vv = window.visualViewport;
    const layoutW = Math.max(1, root.clientWidth || window.innerWidth || 1);
    const layoutH = Math.max(1, root.clientHeight || window.innerHeight || 1);
    const W = Math.max(1, vv && vv.width ? vv.width : layoutW);
    const H = Math.max(1, vv && vv.height ? vv.height : layoutH);
    const left = vv ? vv.offsetLeft || 0 : 0;
    const top = vv ? vv.offsetTop || 0 : 0;
    const rot = H > W;
    const sceneW = rot ? 900 : 1600;
    const sceneH = rot ? 1600 : 900;
    const s = Math.min(W / sceneW, H / sceneH);

    rotated = rot;
    curScale = s;

    const tx = rot ? left + (W + sceneW * s) / 2 : left + (W - sceneW * s) / 2;
    const ty = top + (H - sceneH * s) / 2;
    const style = root.style;
    style.setProperty('--s', String(s));
    style.setProperty('--r', rot ? '90deg' : '0deg');
    style.setProperty('--tx', tx + 'px');
    style.setProperty('--ty', ty + 'px');
  }

  function scheduleFit() {
    if (fitFrame) cancelAnimationFrame(fitFrame);
    fitFrame = requestAnimationFrame(() => {
      fitFrame = 0;
      fit();
    });
  }

  window.addEventListener('resize', scheduleFit, { passive: true });
  window.addEventListener('orientationchange', () => {
    scheduleFit();
    setTimeout(scheduleFit, 120);
    setTimeout(scheduleFit, 360);
  }, { passive: true });
  if (window.screen && screen.orientation && screen.orientation.addEventListener) {
    screen.orientation.addEventListener('change', scheduleFit);
  }
  if (window.visualViewport) {
    window.visualViewport.addEventListener('resize', scheduleFit, { passive: true });
    window.visualViewport.addEventListener('scroll', scheduleFit, { passive: true });
  }
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(scheduleFit);
  scheduleFit();

  /* плавный свайп пальцем в повёрнутом на 90° макете */
  (() => {
    let st = null, raf = 0;
    const scrollerOf = (t) => {
      while (t && t !== document) {
        if (t === main || (t.classList && (t.classList.contains('mmsgs') || t.classList.contains('mthreads')))) return t;
        t = t.parentNode;
      }
      return null;
    };
    document.addEventListener('touchstart', (e) => {
      cancelAnimationFrame(raf);
      if (!rotated || e.touches.length !== 1) { st = null; return; }
      const el = scrollerOf(e.target);
      if (!el) { st = null; return; }
      const t = e.touches[0];
      st = { el, x: t.clientX, y: t.clientY, sx: t.clientX, sy: t.clientY, t: Date.now(), moved: false, v: 0 };
    }, { passive: true });
    document.addEventListener('touchmove', (e) => {
      if (!st) return;
      const t = e.touches[0];
      if (!st.moved && Math.abs(t.clientX - st.sx) + Math.abs(t.clientY - st.sy) < 8) return;
      st.moved = true;
      if (e.cancelable) e.preventDefault();
      const dx = t.clientX - st.x, dy = t.clientY - st.y;
      const d = (dx - dy) / curScale;
      st.el.scrollTop += d;
      const now = Date.now();
      st.v = d / Math.max(1, now - st.t);
      st.t = now; st.x = t.clientX; st.y = t.clientY;
    }, { passive: false });
    document.addEventListener('touchend', () => {
      if (!st) return;
      const s = st; st = null;
      if (s.moved) {
        suppressClick = Date.now() + 300;
        let v = s.v * 16;
        (function step() {
          if (Math.abs(v) < 0.4) return;
          s.el.scrollTop += v; v *= 0.95;
          raf = requestAnimationFrame(step);
        })();
      }
    }, { passive: true });
    document.addEventListener('click', (e) => { if (Date.now() < suppressClick) { e.stopPropagation(); e.preventDefault(); } }, true);
  })();

  /* ---------- инициализация ---------- */
  applyLang();
  updateBadges(state.pendingRegs);

  const parseHash = () => {
    const h = location.hash.slice(1);
    if (!h) return ['home', 'general'];
    if (h.startsWith('settings/')) return ['settings', h.slice(9) || 'general'];
    return [h, 'general'];
  };
  const [initV, initSub] = parseHash();
  state.view = ['home', 'video', 'audio', 'photo', 'settings'].includes(initV) ? initV : 'home';
  const validSubs = ['general', 'devices', 'accounts', 'mail', 'about'];
  state.sub = validSubs.includes(initSub) ? initSub : 'general';
  addEventListener('hashchange', () => {
    const [v, s] = parseHash();
    go(v, s);
  });

  render();
  storage();
  setInterval(pollStatus, 4000);
  pollStatus();
})();
