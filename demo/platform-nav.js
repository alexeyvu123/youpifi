// Shared sidebar and small helpers for the youpifi creator-program screens.
// Usage: <aside class="side" data-page="campaigns" data-sub="holiday"></aside><script src="platform-nav.js"></script>
(() => {
  const ICON = {
    overview: '<path d="M4 11.5 12 5l8 6.5V19a1 1 0 0 1-1 1h-4.5v-5h-5v5H5a1 1 0 0 1-1-1z"/>',
    campaigns: '<rect x="3.5" y="5.5" width="17" height="13" rx="3"/><path d="m10.5 9.5 4 2.5-4 2.5z"/>',
    people: '<circle cx="9" cy="9" r="3.2"/><path d="M3.5 19c.6-3 2.8-4.6 5.5-4.6s4.9 1.6 5.5 4.6"/><circle cx="16.8" cy="9.6" r="2.4"/><path d="M16 14.4c2.3 0 4 1.3 4.5 3.6"/>',
    balance: '<rect x="3.5" y="6" width="17" height="12.5" rx="2.5"/><path d="M3.5 10h17M7.5 14.5h3"/>',
    company: '<path d="M5 20V6.5L12 4l7 2.5V20"/><path d="M9 9h.01M12 9h.01M15 9h.01M9 12.5h.01M12 12.5h.01M15 12.5h.01M10 20v-3.5h4V20"/>',
  };
  const PAGES = [
    ['overview', 'Overview', 'cp-overview.html'],
    ['campaigns', 'Campaigns', 'campaigns.html'],
    ['people', 'People', 'cp-people.html'],
    ['balance', 'Balance', 'cp-balance.html'],
    ['company', 'Company', 'cp-company.html'],
  ];
  const side = document.currentScript.previousElementSibling;
  const page = side.dataset.page, sub = side.dataset.sub;
  const cur = on => on ? ' aria-current="page"' : '';
  const icon = k => `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${ICON[k]}</svg>`;
  const items = PAGES.map(([k, label, href]) => {
    let html = `<a href="${href}"${cur(k === page && !sub)}>${icon(k)}${label}</a>`;
    if (k === 'campaigns') html += `
      <div class="subnav">
        <a href="campaign.html"${cur(sub === 'holiday')}><span class="dot-live" aria-hidden="true"></span>Holiday launch</a>
        <a href="analytics.html"${cur(sub === 'analytics')} style="padding-left:27px">Analytics</a>
        <a href="campaign-new.html"${cur(sub === 'new')}>+ New campaign</a>
      </div>`;
    return html;
  }).join('\n      ');
  side.innerHTML = `
    <div class="side-top">
      <a href="cp-overview.html" class="logo">youpifi</a>
      <a href="login.html" class="logout">Log out</a>
    </div>
    <nav class="nav" aria-label="Main">
      ${items}
    </nav>
    <div class="me">
      <a class="me-card" href="cp-company.html">
        <span style="display:grid;place-items:center;flex:none;width:36px;height:36px;border-radius:50%;background:var(--matcha);color:var(--green-text);font-size:13px;font-weight:600">AV</span>
        <span><b>Alexey Vu</b><small>Calm Studio GmbH</small></span>
      </a>
      <a href="login.html" class="logout">Log out</a>
    </div>`;

  // Avatars drawn in Figma ("youpifi — creator avatars"). Same handle, same avatar on every screen.
  const AV_PICK = { 'olena.k': 10, 'mateo.makes': 6, 'mei.t': 1, 'priya.n': 8, 'tomasz.w': 11, 'lucas.vlogs': 2, 'ana.s': 4, 'kofi.films': 3,
    'linh.p': 7, 'sofia.r': 12, 'jonas.b': 9, 'amara.w': 5, 'rafa.c': 6, 'chen.w': 2, 'nina.ugc': 7, 'arjun.m': 11, 'lea.s': 4,
    'kwame.a': 3, 'marta.n': 12, 'hiro.s': 9, 'isa.g': 8, 'dmytro.b': 5, 'grace.l': 1, 'dan.hughes': 2 };
  const ASSETS = '../assets/';
  window.yp = {
    flag: code => `${ASSETS}flags/${code}.svg`,
    face(handle) {
      let n = AV_PICK[handle];
      if (!n) { let h = 0; for (const ch of handle) h = (h * 31 + ch.charCodeAt(0)) >>> 0; n = h % 12 + 1; }
      return `<img src="${ASSETS}avatars/avatar-${String(n).padStart(2, '0')}.svg" alt="">`;
    },
    money: (n, cents = true) => (n < 0 ? '−' : '') + '$' + Math.abs(n).toLocaleString('en-US', { minimumFractionDigits: cents ? 2 : 0, maximumFractionDigits: cents ? 2 : 0 }),
    short: n => n >= 1e6 ? (n / 1e6).toLocaleString('en-US', { maximumFractionDigits: 1 }) + 'M' : n >= 1000 ? (n / 1000).toLocaleString('en-US', { maximumFractionDigits: 1 }) + 'k' : String(n),
    esc: s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;'),
    toast(text) {
      const t = document.getElementById('toast');
      t.querySelector('span').textContent = text;
      t.classList.add('show');
      clearTimeout(t._h);
      t._h = setTimeout(() => t.classList.remove('show'), 2600);
    },
  };
  document.addEventListener('click', e => {
    const b = e.target.closest('[data-toast]');
    if (b) window.yp.toast(b.dataset.toast);
  });
})();
