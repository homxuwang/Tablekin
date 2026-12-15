// Lightweight mobile-first H5 menu browsing & guest ordering pages served by Cloudflare Workers.
// Private kitchen menus are strictly gated by active invite codes; no raw inventory, member lists,
// private recipes, or other diners' orders are ever exposed here.

import { getThemeSpec } from './entitlements';

export function escapeHtml(input: string): string {
  return input
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export function renderH5ErrorPage(title: string, message: string, en = false): string {
  const safeTitle = escapeHtml(title);
  const safeMsg = escapeHtml(message);
  return `<!doctype html>
<html lang="${en ? 'en' : 'zh-CN'}">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <title>${safeTitle} · ${en ? 'Tablejo' : '一桌人 Tablejo'}</title>
  <style>
    body { margin:0; font-family:-apple-system,BlinkMacSystemFont,"PingFang SC","Helvetica Neue",sans-serif; background:#F7F4EF; color:#1C1917; min-height:100vh; display:flex; align-items:center; justify-content:center; padding:24px; box-sizing:border-box; }
    .card { max-width:380px; width:100%; background:#FFFDF9; border:1px solid #E7E0D5; border-radius:20px; padding:28px 24px; text-align:center; box-shadow:0 8px 28px rgba(45,32,20,.06); }
    .brand { font-size:12px; letter-spacing:2px; color:#8C7A6B; margin-bottom:10px; }
    h1 { margin:0 0 10px; font-size:20px; font-weight:700; }
    p { margin:0; font-size:14px; line-height:1.6; color:#57534E; }
  </style>
</head>
<body>
  <div class="card">
    <div class="brand">${en ? 'TABLEJO' : '一桌人 · TABLEJO'}</div>
    <h1>${safeTitle}</h1>
    <p>${safeMsg}</p>
  </div>
</body>
</html>`;
}

export function renderH5ChefInvitePage(params: {
  english?: boolean;
  kitchenName: string;
  inviteCode: string;
  deepLink: string;
}): string {
  const en = params.english;
  const safeName = escapeHtml(params.kitchenName);
  const safeCode = escapeHtml(params.inviteCode);
  const safeDeepLink = escapeHtml(params.deepLink);
  return `<!doctype html>
<html lang="${en ? 'en' : 'zh-CN'}">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <title>${en ? 'Co-host invitation' : '共同主厨邀请'} · ${safeName}</title>
  <style>
    body { margin:0; font-family:-apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif; background:#F7F4EF; color:#1C1917; min-height:100vh; display:flex; align-items:center; justify-content:center; padding:24px; box-sizing:border-box; }
    .card { max-width:400px; width:100%; background:#FFFDF9; border:1px solid #E7E0D5; border-radius:22px; padding:28px 24px; text-align:center; box-shadow:0 8px 28px rgba(45,32,20,.06); }
    .tag { display:inline-block; font-size:12px; color:#A84310; background:#FBECE3; padding:4px 10px; border-radius:999px; font-weight:600; margin-bottom:12px; }
    h1 { margin:0 0 8px; font-size:21px; }
    p { margin:0 0 18px; font-size:14px; line-height:1.6; color:#57534E; }
    .code { font-size:26px; font-weight:700; letter-spacing:4px; background:#F3EDE4; padding:14px; border-radius:14px; margin-bottom:16px; }
    .btn { display:block; width:100%; box-sizing:border-box; padding:13px 16px; border-radius:999px; border:none; background:#1C1917; color:#FFFDF9; font-size:15px; font-weight:600; text-decoration:none; cursor:pointer; }
    .hint { margin-top:12px; font-size:12px; color:#8C7A6B; }
  </style>
</head>
<body>
  <div class="card">
    <div class="tag">${en ? 'Co-host invitation' : '共同主厨邀请'}</div>
    <h1>${safeName}</h1>
    <p>${en ? 'Open Tablejo, tap Join kitchen and enter the code below to help manage this kitchen.' : '这是共同管理厨房的专属邀请码。请打开「一桌人 Tablejo」App，点击「加入厨房」并输入下方邀请码。'}</p>
    <div class="code" id="code">${safeCode}</div>
    <a class="btn" href="${safeDeepLink}">${en ? 'Join in Tablejo' : '打开一桌人 App 加入'}</a>
    <p class="hint">${en ? 'You can also copy the code into the app.' : '也可以直接复制上方邀请码到 App 中输入'}</p>
  </div>
</body>
</html>`;
}

export function renderH5OrderPage(params: {
  english?: boolean;
  inviteCode: string;
  kitchenName: string;
  kitchenDescription: string;
  story?: string;
  chefBio?: string;
  openStatus?: string;
  bookingHours?: string;
  themeId?: string;
  coverUrl: string | null;
}): string {
  const en = params.english;
  const safeCode = escapeHtml(params.inviteCode);
  const safeName = escapeHtml(params.kitchenName);
  const safeDesc = escapeHtml(params.kitchenDescription);
  const safeStory = escapeHtml(params.story ?? '');
  const safeChefBio = escapeHtml(params.chefBio ?? '');
  const safeHours = escapeHtml(params.bookingHours ?? '');
  const openStatus = params.openStatus ?? 'open';
  const statusLabel =
    openStatus === 'closed' ? (en ? 'Closed' : '暂时打烊') :
    openStatus === 'reservation' ? (en ? 'Reservations only' : '仅接受预约') : (en ? 'Open' : '今日营业');
  const safeCover = params.coverUrl ? escapeHtml(params.coverUrl) : '';
  const jsCode = JSON.stringify(params.inviteCode);
  const jsClosed = openStatus === 'closed' ? 'true' : 'false';
  const theme = getThemeSpec(params.themeId);

  return `<!doctype html>
<html lang="${en ? 'en' : 'zh-CN'}" data-theme="${escapeHtml(theme.id)}">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <title>${safeName} · ${en ? 'Tablejo menu' : '一桌人点菜'}</title>
  <style>
    :root { --bg:#F7F4EF; --card:${theme.paper}; --soft:${theme.badgeBg}; --border:#E6DED2; --ink:${theme.ink}; --muted:#78716C; --accent:${theme.accent}; --hero:${theme.headerBg}; --danger:#DC2626; }
    * { box-sizing:border-box; }
    body { margin:0; font-family:-apple-system,BlinkMacSystemFont,"PingFang SC","Helvetica Neue",sans-serif; background:var(--bg); color:var(--ink); padding-bottom:100px; }
    .hero { position:relative; background:var(--hero); color:#FFFDF9; padding:26px 20px 22px; overflow:hidden; }
    .hero-bg { position:absolute; inset:0; width:100%; height:100%; object-fit:cover; opacity:.38; }
    .hero-inner { position:relative; max-width:640px; margin:0 auto; }
    .badge { display:inline-block; font-size:11px; letter-spacing:1px; background:rgba(255,253,249,.18); padding:4px 10px; border-radius:999px; margin-bottom:10px; }
    .hero h1 { margin:0 0 6px; font-size:24px; font-weight:700; }
    .hero p { margin:0; font-size:13.5px; opacity:.9; line-height:1.5; }
    .wrap { max-width:640px; margin:0 auto; padding:16px; }
    .tabs { display:flex; gap:8px; overflow-x:auto; padding-bottom:8px; margin-bottom:10px; }
    .tab { flex:0 0 auto; padding:7px 14px; border-radius:999px; border:1px solid var(--border); background:var(--card); color:var(--muted); font-size:13px; font-weight:600; cursor:pointer; }
    .tab.active { background:var(--ink); color:#FFFDF9; border-color:var(--ink); }
    .card { background:var(--card); border:1px solid var(--border); border-radius:16px; padding:14px; margin-bottom:12px; }
    .dish { display:flex; gap:12px; align-items:center; }
    .dish img, .dish .ph { width:72px; height:72px; border-radius:12px; object-fit:cover; flex-shrink:0; background:var(--soft); display:flex; align-items:center; justify-content:center; font-size:24px; color:var(--muted); }
    .dish-info { flex:1; min-width:0; }
    .dish-name { overflow-wrap:anywhere; font-size:15.5px; font-weight:700; margin:0 0 4px; }
    .dish-desc { font-size:12.5px; color:var(--muted); margin:0 0 6px; line-height:1.4; }
    .meta { display:flex; flex-wrap:wrap; gap:6px; align-items:center; }
    .pill { font-size:11px; padding:2px 8px; border-radius:999px; background:var(--soft); color:#57534E; }
    .pill.warn { background:#FEE2E2; color:var(--danger); }
    .stepper { display:flex; align-items:center; gap:8px; flex-shrink:0; }
    .step-btn { width:28px; height:28px; border-radius:999px; border:1px solid var(--border); background:var(--card); font-size:16px; font-weight:700; cursor:pointer; color:var(--ink); }
    .step-btn.add { background:var(--ink); color:#FFFDF9; border-color:var(--ink); }
    .step-btn:disabled { opacity:.35; cursor:not-allowed; }
    .bar { position:fixed; left:0; right:0; bottom:0; background:rgba(255,253,249,.95); backdrop-filter:blur(12px); border-top:1px solid var(--border); padding:12px 16px calc(12px + env(safe-area-inset-bottom)); }
    .bar-inner { max-width:640px; margin:0 auto; display:flex; align-items:center; justify-content:space-between; gap:12px; }
    .btn-primary { padding:11px 22px; border-radius:999px; border:none; background:var(--accent); color:#FFFDF9; font-size:14.5px; font-weight:700; cursor:pointer; }
    .btn-primary:disabled { opacity:.45; cursor:not-allowed; }
    .modal { position:fixed; inset:0; background:rgba(28,25,23,.5); display:none; align-items:flex-end; justify-content:center; z-index:20; }
    .modal.open { display:flex; }
    .sheet { width:100%; max-width:640px; background:var(--card); border-radius:22px 22px 0 0; padding:20px; max-height:85vh; overflow-y:auto; }
    label { display:block; font-size:12.5px; color:var(--muted); margin:10px 0 4px; }
    input, select, textarea { width:100%; padding:10px 12px; border-radius:10px; border:1px solid var(--border); background:#FFF; font-size:14px; font-family:inherit; }
    .err { background:#FEF2F2; color:var(--danger); border:1px solid #FECACA; padding:10px 12px; border-radius:12px; font-size:13px; margin-bottom:12px; display:none; }
    .order-item { display:flex; justify-content:space-between; align-items:center; padding:8px 0; border-bottom:1px solid var(--soft); font-size:13.5px; }
    .order-item:last-child { border-bottom:none; }
    .link-btn { background:none; border:none; color:var(--accent); font-size:13px; font-weight:600; cursor:pointer; padding:4px 0; }
  </style>
</head>
<body>
  <div class="hero">
    ${safeCover ? `<img class="hero-bg" src="${safeCover}" alt="" />` : ''}
    <div class="hero-inner">
      <div class="badge">${escapeHtml(statusLabel)} · ${en ? 'Tablejo' : '一桌人私房小馆'}</div>
      <h1>${safeName}</h1>
      ${safeChefBio ? `<p style="font-weight:600;margin-bottom:4px;">${en ? 'Host: ' : '主厨：'}${safeChefBio}</p>` : ''}
      ${safeStory ? `<p>${safeStory}</p>` : safeDesc ? `<p>${safeDesc}</p>` : `<p>${en ? 'Pick your favorites and send them to your host.' : '选好想吃的菜，告诉大厨一声吧。'}</p>`}
      ${safeHours ? `<p style="margin-top:6px;font-size:12px;opacity:.85;">${en ? 'Hours: ' : '可预约时段：'}${safeHours}</p>` : ''}
    </div>
  </div>

  <div class="wrap">
    ${openStatus === 'closed' ? `<div class="card" style="background:#FBECE3;border-color:#EBC5B0;color:#8A3B12;font-size:13.5px;">${en ? 'The kitchen is closed. Browse now and order when it reopens.' : '小馆目前暂时打烊，可以先逛逛菜单，营业后再来点餐。'}</div>` : ''}
    <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:12px;">
      <span style="font-size:13px;color:var(--muted)">${en ? 'No account needed' : '无需注册，直接选菜'}</span>
      <a class="link-btn" href="tablejo://join?code=${encodeURIComponent(params.inviteCode)}">${en ? 'Open in app' : '在 App 中打开'}</a>
    </div>
    <div id="errBox" class="err"></div>
    <div class="tabs" id="catTabs"></div>
    <div id="dishList"><div class="card">${en ? 'Loading menu…' : '正在加载菜单…'}</div></div>

    <div id="myOrdersSection" style="display:none; margin-top:20px;">
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
        <strong style="font-size:15px;">${en ? 'My orders' : '我刚刚点的单'}</strong>
        <button class="link-btn" onclick="refreshOrders()">${en ? 'Refresh' : '刷新状态'}</button>
      </div>
      <div id="myOrdersList"></div>
    </div>
  </div>

  <div class="bar">
    <div class="bar-inner">
      <div>
        <div id="cartSummary" style="font-size:14.5px;font-weight:700;">${en ? 'Your cart is empty' : '还没有选菜'}</div>
        <div style="font-size:12px;color:var(--muted);">${en ? 'Code' : '邀请码'} ${safeCode}</div>
      </div>
      <button class="btn-primary" id="checkoutBtn" disabled onclick="openCheckout()">${en ? 'Review order' : '告诉大厨我想吃这些'}</button>
    </div>
  </div>

  <div class="modal" id="checkoutModal">
    <div class="sheet">
      <div style="display:flex;justify-content:space-between;align-items:center;">
        <strong style="font-size:17px;">${en ? 'Review order' : '确认点菜'}</strong>
        <button class="link-btn" onclick="closeCheckout()">${en ? 'Close' : '关闭'}</button>
      </div>
      <div id="checkoutItems" style="margin:12px 0;"></div>
      <label>${en ? 'Your name (required)' : '你的称呼（必填）'}</label>
      <input id="dinerNameInput" maxlength="16" placeholder="${en ? 'e.g. Alex' : '比如：小明、表姐'}" />
      <label>${en ? 'Meal date' : '就餐日期'}</label>
      <input id="orderDateInput" type="date" />
      <label>${en ? 'Meal time' : '就餐时间'}</label>
      <select id="mealTypeInput" onchange="toggleTimeInput()">
        ${openStatus === 'reservation' ? '' : `<option value="asap">${en ? 'As soon as possible (today)' : '尽快开饭（仅今日）'}</option>`}
        <option value="point">${en ? 'Choose a time' : '指定时间'}</option>
      </select>
      <div id="timePointWrap" style="display:none;">
        <label>${en ? 'Time' : '几点吃'}</label>
        <input id="mealTimeStartInput" type="time" value="18:30" />
      </div>
      <label>${en ? 'Dietary notes (optional)' : '口味备注（选填）'}</label>
      <textarea id="noteInput" rows="2" maxlength="120" placeholder="${en ? 'e.g. Mild, no cilantro' : '比如：微辣、不要香菜'}"></textarea>
      <div style="margin-top:16px;">
        <button class="btn-primary" style="width:100%;" id="submitOrderBtn" onclick="submitOrder()">${en ? 'Send to host' : '发送给大厨'}</button>
      </div>
    </div>
  </div>

  <script>
    const INVITE_CODE = ${jsCode};
    const IS_CLOSED = ${jsClosed};
    const TOKEN_KEY = 'tablejo_h5_token_' + INVITE_CODE;
    const NAME_KEY = 'tablejo_h5_name';
    let h5Token = localStorage.getItem(TOKEN_KEY) || '';
    let menuData = { categories: [], dishes: [], availability: {} };
    let activeCat = 0;
    let cart = {};

    function showErr(msg) {
      const box = document.getElementById('errBox');
      if (!msg) { box.style.display = 'none'; box.textContent = ''; return; }
      box.textContent = msg;
      box.style.display = 'block';
    }

    function todayStr() {
      const d = new Date();
      return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
    }

    async function ensureSession(dinerName) {
      if (h5Token && !dinerName) return h5Token;
      const res = await fetch('/h5/api/session', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ code: INVITE_CODE, dinerName: dinerName || localStorage.getItem(NAME_KEY) || '${en ? 'Guest' : '好友'}' })
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || 'session_failed');
      h5Token = data.token;
      localStorage.setItem(TOKEN_KEY, h5Token);
      return h5Token;
    }

    async function h5Fetch(path, opts) {
      await ensureSession();
      const res = await fetch(path, Object.assign({}, opts, {
        headers: Object.assign({ 'Authorization': 'Bearer ' + h5Token, 'Content-Type': 'application/json' }, (opts && opts.headers) || {})
      }));
      const data = await res.json().catch(() => ({}));
      if (res.status === 401 || res.status === 403) {
        if (data.error === 'invite_revoked' || data.error === 'invite_expired' || data.error === 'invite_code_not_found') {
          localStorage.removeItem(TOKEN_KEY);
          throw new Error('${en ? 'Ask your host for a new invitation.' : '该邀请链接已失效，请联系厨房主人重新分享'}');
        }
        localStorage.removeItem(TOKEN_KEY);
        h5Token = '';
      }
      if (!res.ok) throw new Error(data.error || ('http_' + res.status));
      return data;
    }

    function renderCats() {
      const tabs = document.getElementById('catTabs');
      const all = [{ id: 0, name: '${en ? 'All' : '全部'}' }].concat(menuData.categories || []);
      tabs.innerHTML = '';
      all.forEach(c => {
        const btn = document.createElement('button');
        btn.className = 'tab' + (activeCat === c.id ? ' active' : '');
        btn.textContent = c.name;
        btn.onclick = () => { activeCat = c.id; renderCats(); renderDishes(); };
        tabs.appendChild(btn);
      });
    }

    function renderDishes() {
      const list = document.getElementById('dishList');
      const dishes = (menuData.dishes || []).filter(d => activeCat === 0 || d.category_id === activeCat);
      if (dishes.length === 0) {
        list.innerHTML = '<div class="card">${en ? 'No dishes in this category yet.' : '当前分类还没有菜品'}</div>';
        return;
      }
      list.innerHTML = '';
      dishes.forEach(d => {
        const av = (menuData.availability || {})[String(d.id)];
        const blocked = !d.is_available || (av && (av.has_expired || (av.can_make !== null && av.can_make <= 0)));
        const qty = cart[d.id] || 0;
        const card = document.createElement('div');
        card.className = 'card dish';
        const media = d.cover_url
          ? '<img src="' + d.cover_url.replace(/"/g, '&quot;') + '" alt="" />'
          : '<div class="ph">' + (d.name ? d.name.slice(0, 1) : '${en ? 'T' : '菜'}') + '</div>';
        let badgeHtml = d.is_signature ? '<span class="pill" style="background:#FBECE3;color:#A84310;font-weight:600;">${en ? 'House favorite' : '主厨招牌'}</span>' : '';
        if (!d.is_available) badgeHtml += '<span class="pill warn">${en ? 'Unavailable' : '暂不可点'}</span>';
        else if (av && av.has_expired) badgeHtml += '<span class="pill warn">${en ? 'Out of stock' : '食材暂缺'}</span>';
        else if (av && av.has_recipe && av.can_make !== null) {
          badgeHtml += av.can_make <= 0 ? '<span class="pill warn">${en ? 'Sold out' : '今日售罄'}</span>' : '<span class="pill">${en ? 'Available: ' : '可做 '}' + av.can_make + '${en ? ' servings' : ' 份'}</span>';
        }
        const tagsHtml = (d.tags || []).slice(0, 3).map(t => '<span class="pill">' + t.replace(/</g, '&lt;') + '</span>').join('');
        card.innerHTML = media +
          '<div class="dish-info"><div class="dish-name"></div><div class="dish-desc"></div><div class="meta">' + badgeHtml + tagsHtml + '</div></div>' +
          '<div class="stepper"></div>';
        card.querySelector('.dish-name').textContent = d.name;
        card.querySelector('.dish-desc').textContent = d.description || '';
        const stepper = card.querySelector('.stepper');
        if (qty > 0) {
          const minus = document.createElement('button');
          minus.className = 'step-btn';
          minus.textContent = '-';
          minus.onclick = () => updateQty(d.id, -1);
          const num = document.createElement('span');
          num.textContent = String(qty);
          num.style.fontWeight = '700';
          stepper.appendChild(minus);
          stepper.appendChild(num);
        }
        const plus = document.createElement('button');
        plus.className = 'step-btn add';
        plus.textContent = '+';
        plus.disabled = IS_CLOSED || blocked || (av && av.can_make !== null && qty >= av.can_make);
        plus.onclick = () => updateQty(d.id, 1);
        stepper.appendChild(plus);
        list.appendChild(card);
      });
    }

    function updateQty(dishId, delta) {
      const next = (cart[dishId] || 0) + delta;
      if (next <= 0) delete cart[dishId];
      else cart[dishId] = next;
      renderDishes();
      updateBar();
    }

    function updateBar() {
      const total = Object.values(cart).reduce((a, b) => a + b, 0);
      const kindCount = Object.keys(cart).length;
      document.getElementById('cartSummary').textContent = total > 0 ? ('${en ? 'Dishes: ' : '已选 '}' + kindCount + '${en ? ' · Servings: ' : ' 道菜 · 共 '}' + total + '${en ? '' : ' 份'}') : '${en ? 'Your cart is empty' : '还没有选菜'}';
      document.getElementById('checkoutBtn').disabled = total === 0;
    }

    function openCheckout() {
      const box = document.getElementById('checkoutItems');
      box.innerHTML = '';
      Object.entries(cart).forEach(([id, qty]) => {
        const dish = (menuData.dishes || []).find(d => String(d.id) === String(id));
        if (!dish) return;
        const row = document.createElement('div');
        row.className = 'order-item';
        const left = document.createElement('span');
        left.textContent = dish.name;
        const right = document.createElement('strong');
        right.textContent = '×' + qty;
        row.appendChild(left);
        row.appendChild(right);
        box.appendChild(row);
      });
      document.getElementById('dinerNameInput').value = localStorage.getItem(NAME_KEY) || '';
      const dateInput = document.getElementById('orderDateInput');
      const syncTime = () => {
        const select = document.getElementById('mealTypeInput');
        const asap = select.querySelector('option[value="asap"]');
        if (asap) asap.disabled = dateInput.value !== todayStr();
        if (!asap || asap.disabled) select.value = 'point';
        toggleTimeInput();
      };
      dateInput.onchange = syncTime;
      dateInput.min = todayStr();
      if (!dateInput.value) dateInput.value = todayStr();
      syncTime();
      document.getElementById('checkoutModal').classList.add('open');
    }

    function closeCheckout() {
      document.getElementById('checkoutModal').classList.remove('open');
    }

    function toggleTimeInput() {
      const type = document.getElementById('mealTypeInput').value;
      document.getElementById('timePointWrap').style.display = type === 'point' ? 'block' : 'none';
    }

    const pendingOrders = new Map();
    async function submitOrder() {
      const dinerName = document.getElementById('dinerNameInput').value.trim();
      if (!dinerName) { alert('${en ? 'Enter your name.' : '请填一下你的称呼'}'); return; }
      localStorage.setItem(NAME_KEY, dinerName);
      const orderDate = document.getElementById('orderDateInput').value || todayStr();
      let mealTimeType = document.getElementById('mealTypeInput').value;
      if (mealTimeType === 'asap' && orderDate !== todayStr()) {
        mealTimeType = 'point';
      }
      const mealTimeStart = mealTimeType === 'point' ? (document.getElementById('mealTimeStartInput').value || '18:30') : null;
      const note = document.getElementById('noteInput').value.trim();
      const items = Object.entries(cart).map(([dishId, quantity]) => ({ dishId: Number(dishId), quantity }));
      const btn = document.getElementById('submitOrderBtn');
      if (btn.disabled || !items.length) return;
      const payload = { items, dinerName, note, orderDate, mealTimeType, mealTimeStart };
      const fingerprint = JSON.stringify(payload);
      const clientRequestId = pendingOrders.get(fingerprint) || Array.from(crypto.getRandomValues(new Uint32Array(4))).join('-');
      pendingOrders.set(fingerprint, clientRequestId);
      btn.disabled = true;
      btn.textContent = '${en ? 'Sending…' : '发送中…'}';
      try {
        await h5Fetch('/h5/api/orders', {
          method: 'POST',
          body: JSON.stringify({ ...payload, clientRequestId })
        });
        pendingOrders.delete(fingerprint);
        cart = {};
        closeCheckout();
        renderDishes();
        updateBar();
        showErr('');
        await refreshOrders();
      } catch (e) {
        const tips = {
          kitchen_closed: '${en ? 'This kitchen is closed.' : '小馆已打烊，请稍后再来'}',
          reservation_time_required: '${en ? 'Choose a meal time.' : '请指定就餐时间'}',
          order_date_past: '${en ? 'Select today or a later date.' : '请选择今天或之后的日期'}',
          rate_limited: '${en ? 'Please wait a moment and try again.' : '操作有点频繁，请稍后再试'}'
        };
        alert(tips[e.message] || '${en ? 'Order not confirmed. Check My orders before retrying.' : '点单未确认，请先查看我的订单再重试'}');
      } finally {
        btn.disabled = false;
        btn.textContent = '${en ? 'Send to host' : '发送给大厨'}';
      }
    }

    async function cancelOrder(orderId) {
      if (!confirm('${en ? 'Cancel this order?' : '确定要撤回这一单吗？'}')) return;
      try {
        await h5Fetch('/h5/api/orders/' + orderId + '/cancel', { method: 'POST' });
        await refreshOrders();
      } catch (e) {
        alert(e.message || '${en ? 'Could not cancel order' : '撤回失败'}');
      }
    }

    async function refreshOrders() {
      try {
        const data = await h5Fetch('/h5/api/orders');
        const orders = data.orders || [];
        const sec = document.getElementById('myOrdersSection');
        const list = document.getElementById('myOrdersList');
        if (orders.length === 0) { sec.style.display = 'none'; return; }
        sec.style.display = 'block';
        list.innerHTML = '';
        const statusMap = { pending: '${en ? 'Pending' : '待回复'}', accepted: '${en ? 'Cooking' : '正在做'}', done: '${en ? 'Ready' : '已做好'}', rejected: '${en ? 'Declined' : '暂做不了'}', cancelled: '${en ? 'Canceled' : '已撤回'}' };
        orders.forEach(o => {
          const card = document.createElement('div');
          card.className = 'card';
          const statusLabel = (o.status === 'pending' && o.acked_at) ? '${en ? 'Seen by host' : '大厨已看'}' : (statusMap[o.status] || o.status);
          const summary = (o.items || []).map(i => i.dish_name + '×' + i.quantity).join('、');
          const top = document.createElement('div');
          top.style.cssText = 'display:flex;justify-content:space-between;align-items:center;margin-bottom:6px;';
          const title = document.createElement('strong');
          title.textContent = o.order_date + ' · ' + statusLabel;
          top.appendChild(title);
          if (o.status === 'pending') {
            const btn = document.createElement('button');
            btn.className = 'link-btn';
            btn.textContent = '${en ? 'Cancel' : '撤回'}';
            btn.onclick = () => cancelOrder(o.id);
            top.appendChild(btn);
          }
          const body = document.createElement('div');
          body.style.cssText = 'font-size:13.5px;color:#57534E;';
          body.textContent = summary;
          card.appendChild(top);
          card.appendChild(body);
          list.appendChild(card);
        });
      } catch (_) {}
    }

    async function init() {
      try {
        menuData = await h5Fetch('/h5/api/menu');
        renderCats();
        renderDishes();
        await refreshOrders();
      } catch (e) {
        showErr(e.message || '${en ? 'Could not load the menu. Refresh to retry.' : '菜单加载失败，请刷新重试'}');
        document.getElementById('dishList').innerHTML = '';
      }
    }
    init();
  </script>
</body>
</html>`;
}

function renderLegalShell(params: {
  title: string;
  subtitle: string;
  badge: string;
  bodyHtml: string;
  footerLinkHref: string;
  footerLinkLabel: string;
}): string {
  const safeTitle = escapeHtml(params.title);
  const safeSubtitle = escapeHtml(params.subtitle);
  const safeBadge = escapeHtml(params.badge);
  return `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
  <title>${safeTitle} · 一桌人 Tablejo</title>
  <style>
    :root { color-scheme: light dark; }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Helvetica Neue", sans-serif;
      background: #F7F4EF;
      color: #1C1917;
      line-height: 1.7;
      -webkit-font-smoothing: antialiased;
    }
    .wrap { max-width: 720px; margin: 0 auto; padding: 32px 20px 64px; }
    .hero { margin-bottom: 22px; }
    .badge {
      display: inline-block;
      font-size: 12px;
      font-weight: 600;
      letter-spacing: 0.4px;
      color: #C7542D;
      background: #FBECE5;
      padding: 4px 11px;
      border-radius: 999px;
      margin-bottom: 12px;
    }
    h1 { margin: 0 0 8px; font-size: 28px; letter-spacing: -0.5px; line-height: 1.25; }
    .sub { margin: 0; font-size: 14.5px; color: #57534E; }
    .card {
      background: #FFFDF9;
      border: 1px solid #E7E0D5;
      border-radius: 20px;
      padding: 24px 22px;
      margin-bottom: 16px;
      box-shadow: 0 6px 24px rgba(45, 32, 20, 0.045);
    }
    h2 { margin: 0 0 10px; font-size: 17px; font-weight: 700; color: #1C1917; }
    p { margin: 0 0 10px; font-size: 14.5px; color: #44403C; }
    p:last-child { margin-bottom: 0; }
    ul { margin: 6px 0 0; padding-left: 20px; color: #44403C; font-size: 14.5px; }
    li { margin-bottom: 6px; }
    a { color: #C7542D; text-decoration: none; font-weight: 600; }
    a:hover { text-decoration: underline; }
    .faq-q { font-weight: 700; color: #1C1917; margin-bottom: 4px; }
    .faq-a { color: #57534E; margin-bottom: 14px; }
    .faq-a:last-child { margin-bottom: 0; }
    .footer {
      margin-top: 28px;
      padding-top: 16px;
      border-top: 1px solid #E7E0D5;
      display: flex;
      justify-content: space-between;
      flex-wrap: wrap;
      gap: 10px;
      font-size: 13px;
      color: #78716C;
    }
    @media (prefers-color-scheme: dark) {
      body { background: #141210; color: #F5EFE6; }
      .sub, p, ul, .faq-a { color: #B8AEA0; }
      .card { background: #1E1B18; border-color: #332E28; box-shadow: none; }
      h2, .faq-q { color: #F5EFE6; }
      .badge { background: #36221B; color: #F08A65; }
      a { color: #F08A65; }
      .footer { border-color: #332E28; color: #8C8275; }
    }
  </style>
</head>
<body>
  <main class="wrap">
    <header class="hero">
      <div class="badge">${safeBadge}</div>
      <h1>${safeTitle}</h1>
      <p class="sub">${safeSubtitle}</p>
    </header>
    ${params.bodyHtml}
    <footer class="footer">
      <span>一桌人 · Tablejo</span>
      <a href="${escapeHtml(params.footerLinkHref)}">${escapeHtml(params.footerLinkLabel)}</a>
    </footer>
  </main>
</body>
</html>`;
}

export function renderPrivacyPolicyPage(): string {
  return renderLegalShell({
    badge: '一桌人 Tablejo · 隐私政策',
    title: '隐私政策（Privacy Policy）',
    subtitle: '生效与更新日期：2026 年 12 月 · 我们仅收集提供私人家庭厨房协作所必需的最少信息，绝不跨应用追踪或出售您的数据。',
    footerLinkHref: '/support',
    footerLinkLabel: '前往技术支持与常见问题 →',
    bodyHtml: `
    <section class="card">
      <h2>1. 我们收集的信息</h2>
      <ul>
        <li><strong>账号信息</strong>：您注册或使用 Apple / Google 登录时提供的邮箱地址、登录标识符及昵称，仅用于账号认证与好友辨识。</li>
        <li><strong>您主动创建的内容</strong>：您创建的厨房、菜单、菜谱、食材库存、点单记录、多人饭局投票、美食回忆录，以及您主动上传的菜品、厨房封面或餐桌照片。</li>
        <li><strong>可选的匿名产品交互统计</strong>：用于改进功能体验的脱敏功能频次计数（不关联个人身份、绝不上传菜谱与照片），您可随时在 App「我的 → 匿名体验改进统计」中关闭。</li>
        <li><strong>匿名崩溃与错误诊断日志（用于排查故障）</strong>：当 App 出现运行异常、网络超时重试或接口错误时，默认会将<strong>已自动脱敏且不关联个人身份</strong>的错误摘要、状态码、App 版本与系统平台上传至服务器，仅用于定位与修复故障，<strong>不记录用户 ID、邮箱、密码、登录令牌、菜谱或照片</strong>，且超过 30 天自动删除。本机同时保存最近 200 条完整本地日志与页面缓存以提升流畅度；您可随时在 App<strong>「我的 → 本地诊断日志」</strong>中关闭自动上报、关闭记录或一键清空。</li>
      </ul>
    </section>

    <section class="card">
      <h2>2. 权限使用说明</h2>
      <ul>
        <li><strong>相册读取权限</strong>：仅在您主动选择厨房封面、菜品照片或美食回忆录图片时使用。</li>
        <li><strong>相机权限</strong>：仅在您主动拍摄菜品或餐桌照片时使用。</li>
        <li><strong>相册写入权限</strong>：仅在您主动保存菜单分享卡或月度/年度回忆卡到系统相册时使用。</li>
      </ul>
    </section>

    <section class="card">
      <h2>3. 数据存储、安全与不追踪承诺</h2>
      <p>我们通过 HTTPS 加密传输您的数据，并使用 Cloudflare D1 与 R2 提供隔离存储；私密图片资源均采用鉴权访问，未经厨房邀请码或成员授权无法访问。</p>
      <p><strong>零追踪承诺</strong>：Tablejo 不接入第三方广告 SDK，不进行跨应用或跨网站追踪（App Tracking Transparency 追踪为否），绝不向第三方出售您的个人信息。</p>
    </section>

    <section class="card">
      <h2>4. 您的数据权利、诊断日志控制与永久注销</h2>
      <p>您对自己的数据拥有完全控制权：可随时编辑或删除厨房、菜品与回忆录；可随时在 App<strong>「我的 → 通知与缓存」</strong>中开关或清理本地页面缓存、按功能自定义提醒事项；也可随时在<strong>「我的 → 本地诊断日志」</strong>中查看、关闭匿名报错自动上报、关闭记录或一键清空全部本地日志。</p>
      <p>您也可随时在 App 内点击<strong>「我的 → 注销账号」</strong>，系统将立即且永久删除您的云端账号及全部关联数据（包括厨房、菜品、图片与点单记录），并同步清除本机缓存与诊断日志。</p>
    </section>

    <section class="card">
      <h2>5. English Summary</h2>
      <p>Tablejo collects only the minimum data needed to run your private family &amp; friends kitchen (account email/identifier, nickname, menus, orders, and photos you explicitly upload). To diagnose crashes and network timeouts, Tablejo may send <strong>anonymous, unlinked error &amp; crash summaries</strong> (error message, HTTP status, app version, and OS platform — automatically redacting emails, tokens, and never including user IDs, recipes, or photos) to our server, where they are automatically deleted after 30 days. You can disable error reporting or clear local logs and page caches anytime in <strong>Profile</strong>. We do not track you across apps or websites, do not sell your data, and provide instant permanent in-app account deletion under <strong>Profile → Delete Account</strong>. For questions, visit our <a href="/support">Support Page</a>.</p>
    </section>`,
  });
}

export function renderSupportPage(): string {
  return renderLegalShell({
    badge: '一桌人 Tablejo · 技术支持',
    title: '技术支持与帮助（Support）',
    subtitle: '为喜欢的人，留一双筷子 · 家人与亲友的私人厨房点菜、备菜与餐桌回忆工具。',
    footerLinkHref: '/privacy',
    footerLinkLabel: '查看隐私政策 →',
    bodyHtml: `
    <section class="card">
      <h2>常见问题（FAQ）</h2>
      <div class="faq-q">1. 如何邀请家人或朋友来我家厨房点菜？</div>
      <p class="faq-a">在「下厨」页进入你的厨房，点击「分享邀请」即可生成专属邀请码或 H5 点餐链接。亲友可在 App 内输入邀请码加入，或直接在微信/浏览器打开 H5 链接免下载浏览菜单并点菜。</p>

      <div class="faq-q">2. 如何切换「极简明朗」与「手绘贴纸」界面皮肤？</div>
      <p class="faq-a">打开底部「我的」标签页，在「外观与偏好 → 界面皮肤」中点击任意皮肤预览卡即可即时切换，并支持浅色、深色与跟随系统模式。</p>

      <div class="faq-q">3. 遇到不当内容如何屏蔽或举报？</div>
      <p class="faq-a">在「好友与请客邀请函」页面中可随时移除或屏蔽对方，也可提交举报；屏蔽后双方互动、邀请与动态将立即拦截。</p>

      <div class="faq-q">4. 如何永久注销账号并清除数据？</div>
      <p class="faq-a">在 App 内进入「我的」，滚动到底部点击「注销账号」并二次确认，系统将永久删除您的账号及全部厨房、菜品、图片与点单数据。</p>

      <div class="faq-q">5. 遇到网络异常或闪退如何反馈诊断日志？</div>
      <p class="faq-a">App 默认会自动上报脱敏且匿名的错误摘要以帮助我们快速修复问题；您也可以进入「我的 → 本地诊断日志」随时关闭自动上报、清空日志，或点击「复制脱敏日志 / 分享」发送完整排查信息给我们。</p>
    </section>

    <section class="card">
      <h2>联系我们（Contact）</h2>
      <p>如果您在使用过程中遇到任何问题、需要恢复协助或有产品建议，欢迎通过以下方式联系开发者团队：</p>
      <ul>
        <li><strong>反馈邮箱</strong>：<a href="mailto:wanghongxu1994@qq.com">wanghongxu1994@qq.com</a></li>
        <li><strong>开源/问题追踪</strong>：<a href="https://github.com/homxuwang/Tablekin/issues" target="_blank" rel="noopener">github.com/homxuwang/Tablekin/issues</a></li>
      </ul>
      <p>我们通常会在 1–2 个工作日内回复您的反馈。</p>
    </section>`,
  });
}

