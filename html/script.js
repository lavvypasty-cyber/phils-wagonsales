const app = document.getElementById('app');
const shopTitle = document.getElementById('shopTitle');
const shopSubtitle = document.getElementById('shopSubtitle');
const backBtn = document.getElementById('backBtn');
const closeBtn = document.getElementById('closeBtn');
const itemList = document.getElementById('itemList');
const searchInput = document.getElementById('searchInput');
const searchWrap = document.getElementById('searchWrap');
const capacityFill = document.getElementById('capacityFill');
const capacityText = document.getElementById('capacityText');
const capacityLabel = document.getElementById('capacityLabel');
const cashText = document.getElementById('cashText');
const hintLine = document.getElementById('hintLine');
const modalOverlay = document.getElementById('modalOverlay');
const modalTitle = document.getElementById('modalTitle');
const modalBody = document.getElementById('modalBody');
const modalSummary = document.getElementById('modalSummary');
const modalCancel = document.getElementById('modalCancel');
const modalConfirm = document.getElementById('modalConfirm');
const toasts = document.getElementById('toasts');

const state = {
  mode: 'owner', // 'owner' | 'customer'
  view: 'home',  // 'home' | 'inventory' | 'stock' | 'remove' | 'browse'
  stock: [],
  inventory: [],
  cash: 0,
  maxItems: 100,
  sellerCid: null,
  citizenid: null,
  filter: '',
  modalConfirmCb: null,
};

const resourceName = (typeof GetParentResourceName === 'function') ? GetParentResourceName() : 'phil_wagonshop';

async function nui(cb, data) {
  try {
    const res = await fetch(`https://${resourceName}/${cb}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json; charset=UTF-8' },
      body: JSON.stringify(data || {}),
    });
    return res;
  } catch (e) { return null; }
}

function esc(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[c]));
}

function showToast(label, message, type) {
  const el = document.createElement('div');
  el.className = 'toast ' + (type || 'info');
  el.innerHTML = `<div class="toast-label">${esc(label)}</div><div class="toast-msg">${esc(message)}</div>`;
  toasts.appendChild(el);
  // cap stack
  while (toasts.children.length > 5) toasts.removeChild(toasts.firstChild);
  setTimeout(() => {
    el.classList.add('out');
    setTimeout(() => el.remove(), 260);
  }, 3400);
}

function capacityClass(pct) {
  if (pct >= 90) return 'stat-fill stat-bad';
  if (pct >= 65) return 'stat-fill stat-warn';
  return 'stat-fill stat-good';
}

function updateCapacity() {
  const used = state.stock.length;
  const max = Math.max(1, state.maxItems || 100);
  const pct = Math.min(100, Math.round((used / max) * 100));
  capacityFill.style.width = pct + '%';
  capacityFill.className = capacityClass(pct);
  capacityText.textContent = `${used} / ${max}`;
  capacityLabel.textContent = state.mode === 'customer' ? 'SHOP STOCK' : 'WAGON CAPACITY';
}

function setCash(v) {
  state.cash = Number(v) || 0;
  cashText.textContent = '$' + state.cash;
}

function filtered(list, keys) {
  const f = state.filter.trim().toLowerCase();
  if (!f) return list;
  return list.filter((it) => keys.some((k) => String(it[k] || '').toLowerCase().includes(f)));
}

/* ---------------- Views ---------------- */

function render() {
  updateCapacity();
  if (state.mode === 'owner') {
    if (state.view === 'home') return renderOwnerHome();
    if (state.view === 'inventory') return renderInventory();
    if (state.view === 'stock') return renderStock();
    if (state.view === 'remove') return renderRemove();
  } else {
    return renderBrowse();
  }
}

function setHeader(title, subtitle, showBack) {
  shopTitle.textContent = title;
  shopSubtitle.textContent = subtitle;
  backBtn.classList.toggle('invisible', !showBack);
}

function menuRow(icon, title, desc, pill) {
  return `<div class="icon-badge">${icon}</div>
    <div class="row-main"><div class="row-title">${esc(title)}</div><div class="row-desc">${esc(desc)}</div></div>
    ${pill ? `<div class="row-side"><span class="pill dim">${esc(pill)}</span></div>` : ''}`;
}

function renderOwnerHome() {
  setHeader('WAGON SHOP', 'STOCK MANAGEMENT', false);
  searchWrap.style.display = 'none';
  hintLine.textContent = 'Manage your travelling store';
  itemList.innerHTML = '';

  const defs = [
    { v: 'inventory', icon: '&#43;', t: 'Add Item', d: 'Stock goods from your saddlebags', p: String(state.inventory.length) + ' ITEMS' },
    { v: 'stock', icon: '&#9776;', t: 'View Stock', d: 'See prices & quantities on the wagon', p: String(state.stock.length) + ' LISTED' },
    { v: 'remove', icon: '&#10005;', t: 'Remove Item', d: 'Pull goods off the wagon', p: state.stock.length ? 'MANAGE' : 'EMPTY' },
  ];
  defs.forEach((d) => {
    const row = document.createElement('div');
    row.className = 'item-row';
    row.innerHTML = menuRow(d.icon, d.t, d.d, d.p);
    row.onclick = () => { state.view = d.v; state.filter = ''; searchInput.value = ''; render(); };
    itemList.appendChild(row);
  });
}

function barFor(qty, max) {
  const pct = Math.max(0, Math.min(100, Math.round((qty / Math.max(1, max)) * 100)));
  const cls = pct > 60 ? 'stat-good' : pct > 25 ? 'stat-warn' : 'stat-bad';
  return `<div class="mini-track"><div class="mini-fill ${cls}" style="width:${pct}%"></div></div>`;
}

function renderInventory() {
  setHeader('ADD ITEM', 'FROM YOUR SADDLEBAGS', true);
  searchWrap.style.display = '';
  hintLine.textContent = 'Pick an item, then set a price';
  const list = filtered(state.inventory, ['label', 'name']);
  itemList.innerHTML = '';
  if (!list.length) {
    itemList.innerHTML = `<div class="empty-note">Your saddlebags are empty.</div>`;
    return;
  }
  const maxHave = Math.max(...list.map((i) => Number(i.amount) || 1), 1);
  list.forEach((it) => {
    const row = document.createElement('div');
    row.className = 'item-row';
    row.innerHTML = `<div class="icon-badge">&#9670;</div>
      <div class="row-main"><div class="row-title">${esc(it.label || it.name)}</div>
      <div class="row-desc">You carry ${esc(it.amount)} &mdash; already listed: ${esc(it.listed || 0)}</div>
      ${barFor(Number(it.amount) || 0, maxHave)}</div>
      <div class="row-side"><span class="pill dim">HAVE ${esc(it.amount)}</span></div>`;
    row.onclick = () => openAddModal(it);
    itemList.appendChild(row);
  });
}

function renderStock() {
  setHeader('WAGON STOCK', 'CURRENT INVENTORY & PRICES', true);
  searchWrap.style.display = '';
  hintLine.textContent = `${state.stock.length} item type(s) on the wagon`;
  const list = filtered(state.stock, ['label', 'name']);
  itemList.innerHTML = '';
  if (!list.length) {
    itemList.innerHTML = `<div class="empty-note">The wagon is empty. Add some goods!</div>`;
    return;
  }
  const maxQty = Math.max(...list.map((i) => Number(i.qty) || 1), 1);
  list.forEach((it) => {
    const row = document.createElement('div');
    row.className = 'item-row';
    row.style.cursor = 'default';
    row.innerHTML = `<div class="icon-badge">&#9670;</div>
      <div class="row-main"><div class="row-title">${esc(it.label || it.name)}</div>
      <div class="row-desc">Stock: ${esc(it.qty)} &mdash; $${esc(it.price)} each</div>
      ${barFor(Number(it.qty) || 0, maxQty)}</div>
      <div class="row-side"><span class="pill">$${esc(it.price)}</span></div>`;
    itemList.appendChild(row);
  });
}

function renderRemove() {
  setHeader('REMOVE ITEM', 'PULL GOODS OFF THE WAGON', true);
  searchWrap.style.display = '';
  hintLine.textContent = 'Removing frees wagon space';
  const list = filtered(state.stock, ['label', 'name']);
  itemList.innerHTML = '';
  if (!list.length) {
    itemList.innerHTML = `<div class="empty-note">Nothing to remove.</div>`;
    return;
  }
  list.forEach((it) => {
    const row = document.createElement('div');
    row.className = 'item-row';
    row.innerHTML = `<div class="icon-badge">&#10005;</div>
      <div class="row-main"><div class="row-title">${esc(it.label || it.name)}</div>
      <div class="row-desc">Remove ${esc(it.qty)} unit(s) from sale</div></div>
      <div class="row-side"><button class="row-action danger">REMOVE</button></div>`;
    row.querySelector('button').onclick = (e) => { e.stopPropagation(); openRemoveModal(it); };
    row.onclick = () => openRemoveModal(it);
    itemList.appendChild(row);
  });
}

function renderBrowse() {
  setHeader('BROWSE SHOP', 'GOODS FOR SALE', false);
  searchWrap.style.display = '';
  const list = filtered(state.stock, ['label', 'name']);
  itemList.innerHTML = '';
  if (!list.length) {
    hintLine.textContent = 'This shop has no goods';
    itemList.innerHTML = `<div class="empty-note">This shop has no items for sale.</div>`;
    return;
  }
  hintLine.textContent = 'Pick goods, then choose quantity';
  const maxQty = Math.max(...list.map((i) => Number(i.qty) || 1), 1);
  list.forEach((it) => {
    const afford = Math.floor(state.cash / Math.max(1, Number(it.price)));
    const can = afford > 0 && Number(it.qty) > 0;
    const pillCls = can ? 'cost-ok' : 'cost-over';
    const row = document.createElement('div');
    row.className = 'item-row highlight-buy' + (can ? '' : ' is-disabled');
    row.innerHTML = `<div class="icon-badge">$</div>
      <div class="row-main"><div class="row-title">${esc(it.label || it.name)}</div>
      <div class="row-desc">$${esc(it.price)} each &mdash; ${esc(it.qty)} available${can ? '' : ' &mdash; cannot afford'}</div>
      ${barFor(Number(it.qty) || 0, maxQty)}</div>
      <div class="row-side"><span class="pill ${pillCls}">$${esc(it.price)}</span><button class="row-action">BUY</button></div>`;
    if (can) {
      row.querySelector('button').onclick = (e) => { e.stopPropagation(); openBuyModal(it); };
      row.onclick = () => openBuyModal(it);
    }
    itemList.appendChild(row);
  });
}

/* ---------------- Modals ---------------- */

function openModal(title, bodyHTML, confirmLabel, onConfirm, summaryHTML) {
  modalTitle.textContent = title;
  modalBody.innerHTML = bodyHTML;
  modalConfirm.textContent = confirmLabel || 'CONFIRM';
  state.modalConfirmCb = onConfirm || null;
  if (summaryHTML) {
    modalSummary.innerHTML = summaryHTML;
    modalSummary.classList.remove('hidden');
  } else {
    modalSummary.classList.add('hidden');
    modalSummary.innerHTML = '';
  }
  modalOverlay.classList.remove('hidden');
  const first = modalBody.querySelector('input');
  if (first) setTimeout(() => first.focus(), 60);
}

function closeModal() {
  modalOverlay.classList.add('hidden');
  state.modalConfirmCb = null;
}

function openAddModal(item) {
  const max = Number(item.amount) || 1;
  openModal(
    'STOCK ' + String(item.label || item.name).toUpperCase().slice(0, 22),
    `<label>Price ($) — each</label><input id="mPrice" type="number" min="1" value="1" />
     <label>Quantity (max ${max})</label><input id="mQty" type="number" min="1" max="${max}" value="1" />`,
    'ADD STOCK',
    () => {
      const price = Number(document.getElementById('mPrice').value);
      const qty = Number(document.getElementById('mQty').value);
      if (!price || price < 1) { showToast('WAGON SHOP', 'Price must be greater than 0.', 'error'); return; }
      if (!qty || qty < 1 || qty > max) { showToast('WAGON SHOP', `Quantity must be 1–${max}.`, 'error'); return; }
      nui('addStock', { name: item.name, price, qty });
      closeModal();
    },
    `Carrying <strong>${esc(max)}</strong> &mdash; already listed <strong>${esc(item.listed || 0)}</strong>`
  );
  const upd = () => {
    const p = Number(document.getElementById('mPrice').value) || 0;
    const q = Number(document.getElementById('mQty').value) || 0;
    modalSummary.innerHTML = `Listing <strong>${q}</strong> &times; ${esc(item.label || item.name)} at <strong>$${p}</strong> each = <strong>$${p * q}</strong>`;
    modalSummary.classList.remove('hidden');
  };
  modalBody.querySelectorAll('input').forEach((i) => (i.oninput = upd));
}

function openRemoveModal(item) {
  openModal(
    'REMOVE ' + String(item.label || item.name).toUpperCase().slice(0, 22),
    `<div class="modal-summary" style="display:block">Pull <strong>${esc(item.qty)}&times; ${esc(item.label || item.name)}</strong> off the wagon?</div>`,
    'REMOVE',
    () => { nui('removeStock', { name: item.name }); closeModal(); },
    null
  );
}

function openBuyModal(item) {
  const price = Number(item.price) || 0;
  const avail = Number(item.qty) || 0;
  const maxAff = Math.min(avail, Math.floor(state.cash / Math.max(1, price)));
  openModal(
    'BUY ' + String(item.label || item.name).toUpperCase().slice(0, 22),
    `<label>Quantity (max ${Math.max(0, maxAff)} — ${avail} available)</label><input id="mBuyQty" type="number" min="1" max="${avail}" value="1" />`,
    'BUY',
    () => {
      const qty = Number(document.getElementById('mBuyQty').value);
      if (!qty || qty < 1 || qty > avail) { showToast('WAGON SHOP', 'Invalid quantity.', 'error'); return; }
      if (qty * price > state.cash) { showToast('WAGON SHOP', `Not enough cash! Need $${qty * price}.`, 'error'); return; }
      nui('buyItem', { sellerCid: state.sellerCid, name: item.name, qty });
      closeModal();
    },
    `Total: <strong>$${price}</strong>`
  );
  const upd = () => {
    const q = Number(document.getElementById('mBuyQty').value) || 0;
    const total = q * price;
    const ok = total <= state.cash && q <= avail && q >= 1;
    modalSummary.innerHTML = `${q}&times; ${esc(item.label || item.name)} = <strong class="${ok ? 'ok' : 'over'}">$${total}</strong> &mdash; you hold $${state.cash}`;
    modalSummary.classList.remove('hidden');
  };
  modalBody.querySelectorAll('input').forEach((i) => (i.oninput = upd));
  upd();
}

/* ---------------- Events ---------------- */

backBtn.onclick = () => {
  if (state.mode === 'owner' && state.view !== 'home') {
    state.view = 'home';
    state.filter = '';
    searchInput.value = '';
    render();
  }
};

closeBtn.onclick = () => { nui('closeUI'); };
modalCancel.onclick = closeModal;
modalConfirm.onclick = () => { if (state.modalConfirmCb) state.modalConfirmCb(); };
modalOverlay.onclick = (e) => { if (e.target === modalOverlay) closeModal(); };
searchInput.oninput = () => { state.filter = searchInput.value; render(); };

document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') {
    if (!modalOverlay.classList.contains('hidden')) closeModal();
    else nui('closeUI');
  }
});

window.addEventListener('message', (e) => {
  const d = e.data || {};
  if (d.action === 'openOwner') {
    state.mode = 'owner';
    state.view = 'home';
    state.stock = d.stock || [];
    state.inventory = d.inventory || [];
    state.maxItems = d.maxItems || 100;
    state.citizenid = d.citizenid || null;
    setCash(d.cash);
    state.filter = '';
    searchInput.value = '';
    closeModal();
    app.classList.remove('hidden');
    render();
  } else if (d.action === 'openCustomer') {
    state.mode = 'customer';
    state.view = 'browse';
    state.stock = d.stock || [];
    state.sellerCid = d.sellerCid || null;
    state.maxItems = d.maxItems || 100;
    setCash(d.cash);
    state.filter = '';
    searchInput.value = '';
    closeModal();
    app.classList.remove('hidden');
    render();
  } else if (d.action === 'refresh') {
    if (d.stock) state.stock = d.stock;
    if (d.inventory) state.inventory = d.inventory;
    if (typeof d.cash !== 'undefined') setCash(d.cash);
    if (d.maxItems) state.maxItems = d.maxItems;
    if (!app.classList.contains('hidden')) render();
  } else if (d.action === 'close') {
    app.classList.add('hidden');
    closeModal();
  } else if (d.action === 'toast') {
    showToast(d.title || 'WAGON SHOP', d.message || '', d.type || 'info');
  }
});
