// Demo data for the analytics screens. Deterministic, so every reload shows the same numbers.
(() => {
  const RATE = 25, CAP = 800;
  // Categorical slots 1–3 of the validated chart palette; identity also shown by legend, icon and table.
  const PLAT = {
    TikTok: { name: 'TikTok', color: '#257de0', icon: '<path d="M14 4v10.5a3.5 3.5 0 1 1-3-3.46M14 4c.4 2.4 2 4 4.5 4.3"/>' },
    Reels: { name: 'Instagram', color: '#f47230', icon: '<rect x="4" y="4" width="16" height="16" rx="5"/><circle cx="12" cy="12" r="3.6"/><path d="M16.8 7.2h.01"/>' },
    Shorts: { name: 'YouTube', color: '#00b894', icon: '<rect x="3.5" y="6" width="17" height="12" rx="4"/><path d="m10.5 9.5 4 2.5-4 2.5z"/>' },
  };
  const COVERS = [['#F6B99A', '#E2725B'], ['#9EC5FE', '#5B7FE2'], ['#B9E4C6', '#3E9C6B'], ['#FFE08A', '#D99A00'], ['#D7C2F5', '#8C6BD6'], ['#F5C2D7', '#D6608F']];

  let seed = 7;
  const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;

  // accounts: [platform, handle, link] where link is connected | public | declared
  const creators = [
    { n: 'Mei Tanaka', h: 'mei.t', c: 'Japan', f: 'jp', acc: [['TikTok', 'connected'], ['Reels', 'public']],
      vids: [['TikTok+Reels', 'Unboxing the app in 30 seconds', 212400, 0.058], ['TikTok', 'Morning routine, but organised', 41200, 0.047]] },
    { n: 'Tomasz Wójcik', h: 'tomasz.w', c: 'Poland', f: 'pl', acc: [['TikTok', 'connected']],
      vids: [['TikTok', 'POV: your flatmate finally pays rent on time', 154000, 0.061]] },
    { n: 'Ana Silva', h: 'ana.s', c: 'Portugal', f: 'pt', acc: [['TikTok', 'connected'], ['Shorts', 'public']],
      vids: [['TikTok+Shorts', 'Shared shopping list hack', 113000, 0.044]] },
    { n: 'Olena Kovalenko', h: 'olena.k', c: 'Ukraine', f: 'ua', acc: [['TikTok', 'connected'], ['Reels', 'public'], ['Shorts', 'declared']],
      vids: [['TikTok', 'Packing for a trip with a checklist', 31000, 0.052], ['Reels', 'Small wins this week', 7000, 0.038], ['TikTok', 'My week in lists', 3000, 0.041]] },
    { n: 'Priya Nair', h: 'priya.n', c: 'India', f: 'in', acc: [['TikTok', 'connected'], ['Reels', 'public'], ['Shorts', 'public']],
      vids: [['TikTok+Reels', 'I tried planning a week in 5 minutes', 18400, 0.049], ['TikTok', 'Day 2 of using the app', 8100, 0.036], ['Shorts', 'Quick tip: shared lists', 4700, 0.029]] },
    { n: 'Kofi Mensah', h: 'kofi.films', c: 'Ghana', f: 'gh', acc: [['TikTok', 'connected'], ['Shorts', 'public']],
      vids: [['TikTok+Shorts', 'Filming a week with the app', 12300, 0.055], ['TikTok', 'Behind the scenes', 6600, 0.043]] },
    { n: 'Lucas Almeida', h: 'lucas.vlogs', c: 'Brazil', f: 'br', acc: [['Reels', 'public'], ['TikTok', 'connected']],
      vids: [['Reels', 'Three apps I actually kept', 16200, 0.051], ['TikTok', 'Honest review after a month', 8600, 0.046]] },
    { n: 'Linh Pham', h: 'linh.p', c: 'Singapore', f: 'sg', acc: [['Reels', 'public']],
      vids: [['Reels', 'Study planner setup', 16000, 0.062]] },
    { n: 'Sofia Rossi', h: 'sofia.r', c: 'Italy', f: 'it', acc: [['TikTok', 'connected']],
      vids: [['TikTok', 'Planning a dinner party', 14200, 0.039]] },
    { n: 'Mateo Ruiz', h: 'mateo.makes', c: 'Mexico', f: 'mx', acc: [['TikTok', 'revoked'], ['Reels', 'public']],
      vids: [['TikTok+Reels', 'The app that ended our group chat fights', 12400, 0.048]] },
    { n: 'Jonas Becker', h: 'jonas.b', c: 'Germany', f: 'de', acc: [['Shorts', 'public']],
      vids: [['Shorts', 'Productivity apps tier list', 11800, 0.034]] },
    { n: 'Amara Wanjiru', h: 'amara.w', c: 'Kenya', f: 'ke', acc: [['TikTok', 'connected']],
      vids: [['TikTok', 'Family calendar reset', 10600, 0.057]] },
    { n: 'Rafael Costa', h: 'rafa.c', c: 'Brazil', f: 'br', acc: [['Reels', 'public'], ['Shorts', 'public']],
      vids: [['Reels+Shorts', 'Weekend plan in one list', 9400, 0.045]] },
    { n: 'Nina Park', h: 'nina.ugc', c: 'United States', f: 'us', acc: [['TikTok', 'connected']],
      vids: [['TikTok', 'UGC test: app walkthrough', 7600, 0.031]] },
    { n: 'Grace Lim', h: 'grace.l', c: 'Philippines', f: 'ph', acc: [['TikTok', 'connected']],
      vids: [['TikTok', 'First look', 18000, 0.0005]] },
    { n: 'Daniel Hughes', h: 'dan.hughes', c: 'United Kingdom', f: 'gb', acc: [['Shorts', 'declared']], vids: [] },
  ];

  const videos = [];
  // Views land in payout weeks front-loaded (60/25/10/5%). The weekly cap applies per creator per week.
  const WEEKS = [0.6, 0.25, 0.1, 0.05];
  creators.forEach((c, ci) => {
    c.first = c.n.split(' ')[0];
    c.posts = c.vids.length;
    c.views = c.vids.reduce((s, v) => s + v[2], 0);
    c.raw = c.views / 1000 * RATE;
    c.earned = WEEKS.reduce((s, w) => s + Math.min(c.views * w / 1000 * RATE, CAP), 0);
    c.vids.forEach(([p, title, views, eng], vi) => {
      const ageDays = 3 + Math.floor(rnd() * 24);
      const tau = 1.5 + rnd() * 5;
      // growth curve over the video's life, 14 points
      const curve = Array.from({ length: 14 }, (_, i) => Math.round(views * (1 - Math.exp(-(i + 1) / tau)) / (1 - Math.exp(-14 / tau))));
      const likes = Math.round(views * eng * 0.88), comments = Math.round(views * eng * 0.12);
      videos.push({
        id: `${c.h}-${vi}`, h: c.h, title, plats: p.split('+'), views, likes, comments, eng,
        earned: c.views ? c.earned * views / c.views : 0, curve,
        age: ageDays === 1 ? 'posted yesterday' : `posted ${ageDays} days ago`, ageDays,
        cover: COVERS[(ci + vi) % COVERS.length],
      });
    });
  });
  const totalViews = videos.reduce((s, v) => s + v.views, 0);

  // Daily views by platform, Nov 2 – Dec 20: a slow ramp with weekend bumps and one viral week.
  const days = [];
  const start = new Date(Date.UTC(2026, 10, 2));
  for (let i = 0; i < 49; i++) {
    const d = new Date(start.getTime() + i * 864e5);
    const ramp = 0.35 + Math.min(1, i / 20) * 0.65;
    const weekend = [0, 6].includes(d.getUTCDay()) ? 1.25 : 1;
    const viral = i >= 30 && i <= 36 ? 1.9 - Math.abs(i - 32) * 0.18 : 1;
    const base = 15000 * ramp * weekend * (0.85 + rnd() * 0.3);
    days.push({
      label: d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' }),
      TikTok: Math.round(base * 0.6 * viral),
      Reels: Math.round(base * 0.29 * (0.9 + rnd() * 0.2)),
      Shorts: Math.round(base * 0.11 * (0.9 + rnd() * 0.2)),
    });
  }

  // Scale the daily series so all days add up to the videos' total views.
  const dsum = days.reduce((s, d) => s + d.TikTok + d.Reels + d.Shorts, 0);
  days.forEach(d => { for (const k of ['TikTok', 'Reels', 'Shorts']) d[k] = Math.round(d[k] * totalViews / dsum); });

  window.ypData = { RATE, CAP, PLAT, creators, videos, days };
})();
