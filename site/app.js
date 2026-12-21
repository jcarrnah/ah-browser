// AH Browser: reads data/realms.json, data/<realm>/latest.json and data/<realm>/history/NN.json (written by
// tools/ahsnap.py) and farming.json (where materials come from, hand-written). Views: Home (wanted items,
// flips, movers, materials, categories), Browse (every item), Farm (zones by what their materials sell for)
// and one item. The address bar holds the view, so every page can be bookmarked.
"use strict";

const WOWHEAD = "forever";   // Wowhead site for links, icons and tooltips: Forever has its own new items (Classic lacks them)
const PAGE = 100;
const CUT = 0.95;            // what a sale pays after the auction house's 5%
const MIN_SEEN = 4;          // scans an item needs before its "usual" price is trusted for flips and movers
const MIN_SOLD = 3;          // flips: units that must look sold lately (stock dropping between scans), so a 400g
                             // listing that sits for weeks doesn't make its "usual" price look like a resale price
// flips are planned for low risk: a smaller sure profit beats a big one that sits unsold
const SALE_SHARE = 0.5;      // share of the stock drops between scans taken as real sales (the rest: expired, cancelled)
const MAX_DAYS = 3;          // the units bought must sell within this many days
const GLUT = 1.5;            // stock now over 1.5x a day ago: a flood of new listings, no flip
const MIN_MARGIN = 0.2;      // profit at least 20% of the gold put in, room for the price to slip
const MIN_EACH = 1000;       // and at least 10s per unit
const FALLING = 0.85;        // last 3 scans' price under 85% of the usual or of a day ago: falling, not a dip; no flip
const MIN_PRICE = 2000;      // movers: both prices at least 20s (cheap items swing by whole percents on a copper)

const $ = (s) => document.querySelector(s);
const $$ = (s) => [...document.querySelectorAll(s)];
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

const SLOTS = {
  INVTYPE_HEAD: "Head", INVTYPE_NECK: "Neck", INVTYPE_SHOULDER: "Shoulder", INVTYPE_BODY: "Shirt",
  INVTYPE_CHEST: "Chest", INVTYPE_ROBE: "Chest", INVTYPE_WAIST: "Waist", INVTYPE_LEGS: "Legs", INVTYPE_FEET: "Feet",
  INVTYPE_WRIST: "Wrist", INVTYPE_HAND: "Hands", INVTYPE_FINGER: "Finger", INVTYPE_TRINKET: "Trinket",
  INVTYPE_CLOAK: "Back", INVTYPE_WEAPON: "One-hand", INVTYPE_SHIELD: "Off hand", INVTYPE_2HWEAPON: "Two-hand",
  INVTYPE_WEAPONMAINHAND: "Main hand", INVTYPE_WEAPONOFFHAND: "Off hand", INVTYPE_HOLDABLE: "Held in off hand",
  INVTYPE_RANGED: "Ranged", INVTYPE_RANGEDRIGHT: "Ranged", INVTYPE_THROWN: "Thrown", INVTYPE_RELIC: "Relic",
  INVTYPE_TABARD: "Tabard", INVTYPE_BAG: "Bag", INVTYPE_QUIVER: "Quiver", INVTYPE_AMMO: "Ammo",
};
const TIME_LEFT = ["?", "Short", "Medium", "Long", "Very long"];
const HOW = { herb: "Herbalism", ore: "Mining", skin: "Skinning", cloth: "Cloth drops", elemental: "Elementals", disenchant: "Disenchanting" };

const state = {
  realms: [], realm: null, data: null, rows: [], byKey: new Map(), byName: new Map(), shown: [],
  sort: "name", dir: 1, page: 0, history: {}, farm: { zones: {}, items: {} }, stars: new Set(),
  how: "", range: 14, view: "home", buffs: { kits: {} }, kitEdits: {}, dmf: { turnins: [] },
};

// ---------------------------------------------------------------- formatting

function money(c) {
  if (c == null) return '<span class="muted">–</span>';
  c = Math.round(c);
  const neg = c < 0;
  c = Math.abs(c);
  const g = Math.floor(c / 10000), s = Math.floor(c / 100) % 100, k = c % 100;
  let out = "";
  if (g) out += `<span class="g">${g.toLocaleString()}<i>g</i></span>`;
  if (g || s) out += `<span class="s">${g ? String(s).padStart(2, "0") : s}<i>s</i></span>`;
  if (!g) out += `<span class="c">${s ? String(k).padStart(2, "0") : k}<i>c</i></span>`;
  return `<span class="money">${neg ? "−" : ""}${out}</span>`;
}

function moneyText(c) {   // short, for chart axes and tooltips
  if (c == null) return "–";
  c = Math.round(c);
  if (c === 0) return "0";
  if (c >= 10000) return (c / 10000).toLocaleString(undefined, { maximumFractionDigits: c >= 1e6 ? 0 : 2 }) + "g";
  if (c >= 100) return (c / 100).toLocaleString(undefined, { maximumFractionDigits: 1 }) + "s";
  return c + "c";
}

function ago(t) {
  const d = Date.now() / 1000 - t;
  if (d < 90) return "just now";
  if (d < 5400) return Math.round(d / 60) + " min ago";
  if (d < 129600) return Math.round(d / 3600) + " h ago";
  return Math.round(d / 86400) + " days ago";
}

const day = (t) => new Date(t * 1000).toLocaleDateString(undefined, { month: "short", day: "numeric" });
const stamp = (t) => new Date(t * 1000).toLocaleString(undefined, { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });

// a change as a signed percent with an arrow (never color alone). Prices: up red (dearer to buy), down green;
// "gain" (things you sell): up green.
function pct(x, cls = "price") {
  if (x == null || !isFinite(x)) return '<span class="muted">–</span>';
  const p = Math.round(x * 100);
  if (!p) return '<span class="muted">±0%</span>';
  const c = cls === "price" ? (p > 0 ? "up" : "down") : (p > 0 ? "pos" : "neg");
  return `<span class="${c}">${p > 0 ? "▲ +" : "▼ "}${p > 999 ? "999+" : p}%</span>`;
}

function itemId(key) { return key.split(".")[0]; }

function whLink(r, inner) {
  const [id, rand] = r.key.split(".");
  const href = `https://www.wowhead.com/${WOWHEAD}/item=${id}`;
  return `<a href="${href}" data-wowhead="item=${id}${rand ? "&rand=" + rand : ""}&domain=${WOWHEAD}" class="rq${r.quality ?? 1}">${inner}</a>`;
}

function refreshWowhead() {
  try { window.$WowheadPower?.refreshLinks?.(); window.WH?.Tooltips?.refreshLinks?.(); } catch (_) { /* tooltips are optional */ }
}

const star = (r) => `<button type="button" class="star${state.stars.has(r.key) ? " on" : ""}" data-star="${esc(r.key)}" aria-label="Want ${esc(r.name)}" aria-pressed="${state.stars.has(r.key)}">${state.stars.has(r.key) ? "★" : "☆"}</button>`;

// ---------------------------------------------------------------- data

async function getJSON(url) {
  const r = await fetch(url, { cache: "no-cache" });
  if (!r.ok) throw new Error(url + ": " + r.status);
  return r.json();
}

function loadStars() {
  try { state.stars = new Set(JSON.parse(localStorage.getItem("ahb.stars") || "[]")); } catch (_) { state.stars = new Set(); }
}
function saveStars() {
  try { localStorage.setItem("ahb.stars", JSON.stringify([...state.stars])); } catch (_) { /* storage is optional */ }
}

async function loadRealm(slug) {
  state.realm = state.realms.find((r) => r.slug === slug) || state.realms[0];
  state.history = {};
  const data = await getJSON(`data/${state.realm.slug}/latest.json`);
  const f = data.fields;
  state.data = data;
  state.rows = data.items.map((a) => {
    const r = {};
    f.forEach((k, i) => (r[k] = a[i]));
    r.vs = r.usual && r.market != null ? r.market / r.usual - 1 : null;
    r.d1 = r.day && r.market != null ? r.market / r.day - 1 : null;
    r.w1 = r.week && r.market != null ? r.market / r.week - 1 : null;
    r.solid = (r.seen ?? 0) >= MIN_SEEN && r.usual != null;
    // resale price: what it has been selling at (sell), never above the usual asking price or the last two days' price
    // (recent), so a price that has been sliding for days doesn't look like a bargain
    r.resell = r.solid && (r.sold ?? 0) >= MIN_SOLD && r.sell ? Math.min(r.sell, r.usual, r.recent ?? Infinity) : null;
    r.plan = planFlip(r, data.usualDays || 14);
    r.flip = r.plan ? r.plan.profit : null;
    r.vflip = r.vendor && r.min != null && r.min < r.vendor ? r.vendor - r.min : null;
    r.lname = r.name.toLowerCase();
    return r;
  });
  state.byKey = new Map(state.rows.map((r) => [r.key, r]));
  state.byName = new Map();
  for (const r of state.rows) if (!state.byName.has(r.name) || r.qty > state.byName.get(r.name).qty) state.byName.set(r.name, r);
  $("#realm").value = state.realm.slug;
  $("#fresh").innerHTML = `Scanned <b>${ago(data.t)}</b> · ${data.auctions.toLocaleString()} auctions`;
  $("#fresh").title = stamp(data.t);
  state.dayLabel = data.dayT ? day(data.dayT) : null;
  state.weekLabel = data.weekT && data.weekT !== data.dayT ? day(data.weekT) : null;
  $("#list th[data-sort=d1]").textContent = state.dayLabel ? "vs " + state.dayLabel : "Change";
  try { localStorage.setItem("ahb.realm", state.realm.slug); } catch (_) { /* storage is optional */ }
  fillTypes();
}

function fillTypes() {
  const types = [...new Set(state.rows.map((r) => r.type).filter(Boolean))].sort();
  $("#type").innerHTML = '<option value="">All categories</option>' + types.map((t) => `<option>${esc(t)}</option>`).join("");
  const slots = [...new Set(state.rows.map((r) => SLOTS[r.slot]).filter(Boolean))].sort();
  $("#slot").innerHTML = '<option value="">Any slot</option>' + slots.map((s) => `<option>${esc(s)}</option>`).join("");
}

function fillSubtypes() {
  const t = $("#type").value;
  const subs = t ? [...new Set(state.rows.filter((r) => r.type === t).map((r) => r.subtype).filter(Boolean))].sort() : [];
  const keep = $("#subtype").value;
  $("#subtype").innerHTML = '<option value="">All</option>' + subs.map((s) => `<option>${esc(s)}</option>`).join("");
  $("#subtype").value = subs.includes(keep) ? keep : "";
  $("#subtype").disabled = !t;
}

// ---------------------------------------------------------------- home

// a compact table of items; cols: [fn(row) -> cell html, class]
function rowsTable(rows, cols, empty) {
  if (!rows.length) return empty ? `<p class="empty-note">${empty}</p>` : "";
  return `<table class="rows"><tbody>${rows.map((r) => `<tr data-key="${esc(r.key)}">
    <td class="star-col">${star(r)}</td>
    <td class="name">${whLink(r, esc(r.name))}<span class="sub">${esc(r.subtype || r.type || "")}</span></td>
    ${cols.map(([fn, cls]) => `<td class="${cls || "num"}">${fn(r)}</td>`).join("")}</tr>`).join("")}</tbody></table>`;
}

const cellLabel = (label, html) => `<span class="sub">${label}</span>${html}`;

// a long table shows its first n rows and a "Show all" button
function clip(el, n) {
  const trs = [...el.querySelectorAll("table.rows > tbody > tr")];
  if (trs.length <= n + 2) return;
  trs.slice(n).forEach((tr) => tr.classList.add("extra"));
  const b = document.createElement("button");
  b.type = "button"; b.className = "show-all";
  const label = () => { b.textContent = el.classList.contains("clip-open") ? "Show fewer" : `Show all ${trs.length}`; };
  b.addEventListener("click", () => { el.classList.toggle("clip-open"); label(); });
  label();
  el.querySelector("table.rows").after(b);
}

// ---------------------------------------------------------------- disenchanting (disenchant.json, tools/disenchant.lua)

const NO_DE = new Set(["INVTYPE_BODY", "INVTYPE_TABARD", "INVTYPE_BAG", "INVTYPE_QUIVER", "INVTYPE_AMMO", "INVTYPE_NON_EQUIP", "INVTYPE_NON_EQUIP_IGNORE", ""]);
// Enchanting skill to disenchant an item: the Classic rule by item level (Forever may differ); epics need 225 or more
function deSkill(ilvl, q) {
  const s = ilvl <= 20 ? 1 : ilvl <= 60 ? 25 * Math.ceil((ilvl - 20) / 5) : 225;
  return q >= 4 ? Math.max(225, s) : s;
}
// what disenchanting one item is worth: { v: copper after the AH cut on the materials, parts: [[id, chance, count]] },
// or null when it can't be disenchanted or its main material has no price. Counts are the table's minimum, not its
// average: three ilvl 61 epics the user disenchanted on Forever (2026-12-09) gave 1 Nexus Crystal each, not "1-2".
function deValue(r) {
  const tiers = state.de?.[r.quality];
  if (!tiers || !r.ilvl || !["Armor", "Weapon"].includes(r.type) || NO_DE.has(r.slot || "")) return null;
  const t = tiers.find(([top]) => r.ilvl <= top);
  if (!t) return null;
  const parts = (r.type === "Weapon" && t[2]) || t[1];
  let v = 0;
  for (const [id, ch, lo, hi] of parts) {
    const m = state.byKey.get(String(id));
    const p = m?.market ?? m?.min;
    if (p == null) { if (ch >= 0.5) return null; continue; }
    v += ch * lo * p;
  }
  return { v: v * CUT, parts: parts.map(([id, ch, lo]) => [id, ch, lo]) };
}
// how many of an item are listed below a price (the scan's price breakdown, else just the lowest)
function countUnder(r, price) {
  const L = r.listings || [];
  if (L.length && L[0].length === 2) return L.filter(([p]) => p < price).reduce((n, [, q]) => n + q, 0);
  return r.min != null && r.min < price ? 1 : 0;
}

// ---------------------------------------------------------------- flip planning

// The best low-risk flip for an item, or null: { n, cost, price, profit, each, days, blind }.
// Buys the n cheapest units and relists them, as the cheapest one left, at the resale price or a copper under the
// next listing, whichever is lower: nothing is ever listed below yours. Sales per day = drops between scans ×
// SALE_SHARE / window; the n units must sell within MAX_DAYS at that rate. Picks the most total profit that passes
// MIN_MARGIN and MIN_EACH. Without the scan's price breakdown (blind) only the lowest price is known, so only an
// item with a single unit listed qualifies.
function falling(r) {
  return !!((r.recent && r.usual && r.recent < r.usual * FALLING) || (r.recent && r.day && r.recent < r.day * FALLING) ||
    (r.qday && r.qty > r.qday * GLUT && r.qty - r.qday >= 3));
}
function planFlip(r, windowDays) {
  if (!r.resell || r.min == null || falling(r)) return null;
  const rate = ((r.sold || 0) * SALE_SHARE) / windowDays;
  if (rate <= 0) return null;
  const R = r.resell;
  const ok = (n, cost, price) => {
    const profit = Math.round(n * price * CUT - cost), days = n / rate;
    return days <= MAX_DAYS && profit >= n * MIN_EACH && profit >= cost * MIN_MARGIN ? { n, cost, price, profit, each: Math.round(profit / n), days } : null;
  };
  const L = r.listings || [];
  if (!(L.length && L[0].length === 2)) {
    const p = (r.qty || 0) === 1 ? ok(1, r.min, R) : null;
    return p && Object.assign(p, { blind: true });
  }
  const units = [];   // unit prices, cheapest first, only as many as could sell in time
  for (const [price, q] of L) {
    for (let i = 0; i < q && units.length < rate * MAX_DAYS + 1; i++) units.push(price);
  }
  let best = null, cost = 0;
  for (let n = 1; n <= units.length && n <= rate * MAX_DAYS; n++) {
    cost += units[n - 1];
    // what's left on the auction house after buying n: the rest of the ladder
    const left = [];
    let skip = n;
    for (const [price, q] of L) { const take = Math.min(skip, q); skip -= take; if (q > take) left.push([price, q - take]); }
    const price = left.length ? Math.min(R, left[0][0] - 1) : R;
    const p = ok(n, cost, price);
    if (p && (!best || p.profit > best.profit)) best = p;
  }
  return best;
}

const daysText = (d) => (d < 1 ? "under a day" : `~${Math.ceil(d)} day${Math.ceil(d) === 1 ? "" : "s"}`);

function renderHome() {
  const rows = state.rows;
  const d = state.data;

  const vflips = rows.filter((r) => r.vflip && r.vflip >= 50).length;
  const flips = rows.filter((r) => r.flip).length;
  const stat = (label, html, small) => `<div class="stat"><b>${label}</b><span>${html}</span>${small ? `<small>${small}</small>` : ""}</div>`;
  $("#h-summary").innerHTML = [
    stat("Last scan", ago(d.t), stamp(d.t)),
    stat("On the auction house", `${d.auctions.toLocaleString()} auctions`, `${rows.length.toLocaleString()} different items`),
    stat("Flips", flips.toLocaleString(), `sell within ${MAX_DAYS} days, ${Math.round(MIN_MARGIN * 100)}%+ profit`),
    stat("Vendor flips", vflips.toLocaleString(), "listed under the vendor price"),
  ].join("");

  const wanted = [...state.stars].map((k) => state.byKey.get(k)).filter(Boolean);
  const gone = [...state.stars].filter((k) => !state.byKey.has(k)).length;
  $("#h-watch .panel-body").innerHTML = rowsTable(wanted, [
    [(r) => cellLabel("Lowest", money(r.min))],
    [(r) => cellLabel("Usual", money(r.usual)), "num hide-s"],
    [(r) => cellLabel(state.dayLabel ? "vs " + state.dayLabel : "Change", pct(r.d1))],
    [(r) => cellLabel("vs usual", pct(r.vs) + (r.flip && r.flip > 0 ? '<span class="tag hot">deal</span>' : ""))],
    [(r) => cellLabel("Available", (r.qty || 0).toLocaleString()), "num hide-s"],
  ], "Nothing wanted yet. Star ☆ items anywhere on the site and they show up here, with their deals.")
    + (gone ? `<p class="empty-note">${gone} wanted item${gone === 1 ? " isn't" : "s aren't"} on the auction house right now.</p>` : "");

  const top = (list, key, n = 10) => list.sort((a, b) => b[key] - a[key]).slice(0, n);
  $("#h-deals .panel-body").innerHTML = rowsTable(top(rows.filter((r) => r.flip), "flip"), [
    [(r) => cellLabel("Buy", `${r.plan.n > 1 ? r.plan.n + " for " : ""}${money(r.plan.cost)}`)],
    [(r) => `<span title="What it has been selling at: ${esc(moneyText(r.resell))}">${cellLabel("Relist at", money(r.plan.price))}</span>`, "num hide-s"],
    [(r) => `<span title="Yours would be the cheapest listed${r.plan.blind ? " (the only one listed)" : ""}; about ${r.sold} sold in 2 weeks, half counted">${cellLabel("Sells in", daysText(r.plan.days))}</span>`, "num hide-s"],
    [(r) => cellLabel("Profit", `<span class="pos">${money(r.plan.profit)}</span>`)],
  ], "No safe flips in this scan.");
  // disenchant flips: gear listed under what its materials sell for (10s or more each)
  const de = [];
  for (const r of rows) {
    if (r.min == null || r.quality < 2) continue;
    const x = deValue(r);
    if (!x || x.v - r.min < 1000) continue;
    de.push(Object.assign(Object.create(r), { de: x, deProfit: Math.round(x.v - r.min), deCount: countUnder(r, x.v) }));
  }
  de.sort((a, b) => b.deProfit * Math.min(b.deCount, 5) - a.deProfit * Math.min(a.deCount, 5));
  const partsText = (x) => x.parts.map(([id, ch, n]) => `${Math.round(ch * 100)}% ${n % 1 ? n.toFixed(1) : n}× ${state.byKey.get(String(id))?.name || "item " + id}`).join(", ");
  $("#h-de .panel-body").innerHTML = rowsTable(de.slice(0, 25), [
    [(r) => cellLabel("Buy at", money(r.min))],
    [(r) => `<span title="${esc(partsText(r.de))}">${cellLabel("Disenchants to", money(r.de.v))}</span>`, "num hide-s"],
    [(r) => cellLabel("Profit each", `<span class="pos">${money(r.deProfit)}</span>`)],
    [(r) => cellLabel("Under value", `${r.deCount}`), "num hide-s"],
    [(r) => cellLabel("Enchanting", `${deSkill(r.ilvl, r.quality)}`), "num"],
  ], "No gear listed under its disenchant value right now.");
  clip($("#h-de .panel-body"), 10);
  $("#h-vendor .panel-body").innerHTML = rowsTable(top(rows.filter((r) => r.vflip && r.vflip >= 50), "vflip"), [
    [(r) => cellLabel("Buy at", money(r.min))],
    [(r) => cellLabel("Vendor pays", money(r.vendor)), "num hide-s"],
    [(r) => cellLabel("Profit each", `<span class="pos">${money(r.vflip)}</span>`)],
  ], "Nothing listed under its vendor price right now.");

  // a single listing moving makes ±1000%: both scans need real volume, and past 4x either way is left out
  const movers = rows.filter((r) => r.d1 != null && r.solid && r.day >= MIN_PRICE && r.market >= MIN_PRICE
    && (r.qty || 0) >= 5 && (r.qday || 0) >= 5 && r.d1 <= 3 && r.d1 >= -0.75);
  const since = state.dayLabel ? `Market price now vs the scan on ${state.dayLabel}` : "Needs two scans a day or more apart";
  $("#h-up .hint").textContent = since;
  $("#h-down .hint").textContent = since;
  const moveCols = [
    [(r) => cellLabel(state.dayLabel || "Before", money(r.day)), "num hide-s"],
    [(r) => cellLabel("Now", money(r.market))],
    [(r) => cellLabel("Change", pct(r.d1))],
  ];
  $("#h-up .panel-body").innerHTML = rowsTable(movers.filter((r) => r.d1 >= 0.1).sort((a, b) => b.d1 - a.d1).slice(0, 10), moveCols,
    "Nothing up 10% or more.");
  $("#h-down .panel-body").innerHTML = rowsTable(movers.filter((r) => r.d1 <= -0.1).sort((a, b) => a.d1 - b.d1).slice(0, 10), moveCols,
    "Nothing down 10% or more.");

  const mats = farmRows().filter((m) => m.r.market && m.info.how !== "disenchant");
  mats.sort((a, b) => (b.r.vs > 0.05) - (a.r.vs > 0.05) || b.r.market - a.r.market);
  $("#h-mats .panel-body").innerHTML = rowsTable(mats.slice(0, 10).map((m) => m.r), [
    [(r) => cellLabel("Market", money(r.market))],
    [(r) => cellLabel("vs usual", pct(r.vs, "gain"))],
    [(r) => cellLabel(HOW[state.farm.items[r.name].how], esc(zonesText(state.farm.items[r.name], 3))), "where hide-s"],
  ], "No farmable materials in this scan.");

  const cats = new Map();
  const bump = (label, type, sub) => {
    const k = type + "|" + (sub || "");
    const c = cats.get(k) || { label, type, sub, n: 0 };
    c.n++;
    cats.set(k, c);
  };
  for (const r of rows) {
    if (r.type === "Trade Goods" && r.subtype) bump(r.subtype, r.type, r.subtype);
    else if (r.type) bump(r.type, r.type, "");
  }
  const order = ["Herb", "Metal & Stone", "Cloth", "Leather", "Enchanting", "Elemental", "Cooking", "Parts", "Consumable", "Recipe", "Armor", "Weapon", "Container"];
  const list = [...cats.values()].filter((c) => c.n >= 5)
    .sort((a, b) => ((order.indexOf(a.label) + 1) || 99) - ((order.indexOf(b.label) + 1) || 99) || b.n - a.n);
  renderKitSummary();
  renderDmf();
  $("#h-cats .panel-body").innerHTML = list.map((c) => {
    const p = new URLSearchParams({ v: "browse", r: state.realm.slug, type: c.type });
    if (c.sub) p.set("subtype", c.sub);
    p.set("sort", "-qty");
    return `<a class="tile" href="#${p}"><b>${esc(c.label === "Other" ? "Other trade goods" : c.label)}</b><span>${c.n.toLocaleString()} items</span></a>`;
  }).join("");
  refreshWowhead();
}

// ---------------------------------------------------------------- buffs

// a kit's groups after this browser's edits: { name, core, items: [name] }
function kitGroups(id) {
  const kit = state.buffs.kits[id];
  const ed = state.kitEdits[id] || { add: [], remove: [] };
  const removed = new Set(ed.remove || []);
  const groups = kit.groups.map((g) => ({ name: g.name, core: !!g.core, note: g.note, items: g.items.filter((n) => !removed.has(n)) }));
  const added = (ed.add || []).filter((n) => !removed.has(n));
  if (added.length) groups.push({ name: "Added", core: true, items: added });
  return groups.filter((g) => g.items.length);
}

// the core kit: one of each, at the lowest buyout; { total, listed, count }
function kitCost(id) {
  let total = 0, listed = 0, count = 0;
  for (const g of kitGroups(id)) if (g.core) for (const n of g.items) {
    count++;
    const r = state.byName.get(n);
    if (r && r.min != null) { total += r.min; listed++; }
  }
  return { total, listed, count };
}

function loadKitEdits() {
  try { state.kitEdits = JSON.parse(localStorage.getItem("ahb.kits") || "{}"); } catch (_) { state.kitEdits = {}; }
}
function saveKitEdits() {
  try { localStorage.setItem("ahb.kits", JSON.stringify(state.kitEdits)); } catch (_) { /* storage is optional */ }
}
function editKit(id, name, add) {
  const ed = state.kitEdits[id] || (state.kitEdits[id] = { add: [], remove: [] });
  ed.add = (ed.add || []).filter((n) => n !== name);
  ed.remove = (ed.remove || []).filter((n) => n !== name);
  const inDefaults = state.buffs.kits[id].groups.some((g) => g.items.includes(name));
  if (add && !inDefaults) ed.add.push(name);
  if (!add && inDefaults) ed.remove.push(name);
  saveKitEdits();
}

function renderKitSummary() {
  const ids = Object.keys(state.buffs.kits || {});
  $("#h-kits").hidden = !ids.length;
  $("#h-kits .panel-body").innerHTML = ids.map((id) => {
    const c = kitCost(id);
    return `<a href="#v=buffs&k=${id}"><b>${esc(state.buffs.kits[id].label)}</b>${money(c.total)}
      <span class="sub">${c.listed} of ${c.count} core items listed</span></a>`;
  }).join("");
}

function renderBuffs() {
  const ids = Object.keys(state.buffs.kits || {});
  $("#kits").innerHTML = ids.map((id) => {
    const c = kitCost(id);
    const groups = kitGroups(id).map((g) => `<p class="kit-group">${esc(g.name)}${g.core ? "" : ' <span class="muted">· not in the kit price</span>'}</p>
      ${g.note ? `<p class="kit-note">${esc(g.note)}</p>` : ""}
      <table class="rows"><tbody>${g.items.map((n) => {
        const r = state.byName.get(n);
        const rm = `<td class="star-col"><button type="button" class="rm" data-kit="${id}" data-kit-rm="${esc(n)}" aria-label="Remove ${esc(n)}">×</button></td>`;
        if (!r) return `<tr class="missing"><td class="star-col"></td><td class="name">${esc(n)}<i>not listed</i></td><td></td><td></td><td></td>${rm}</tr>`;
        return `<tr data-key="${esc(r.key)}"><td class="star-col">${star(r)}</td>
          <td class="name">${whLink(r, esc(r.name))}<span class="sub">${(r.qty || 0).toLocaleString()} available</span></td>
          <td class="num">${cellLabel("Lowest", money(r.min))}</td>
          <td class="num hide-s">${cellLabel("Usual", money(r.usual))}</td>
          <td class="num">${cellLabel("vs usual", pct(r.vs))}</td>${rm}</tr>`;
      }).join("")}</tbody></table>`).join("");
    return `<div class="panel kit" id="kit-${id}">
      <div class="panel-head"><h2>${esc(state.buffs.kits[id].label)}</h2>
        <span class="kit-total">Core kit ${money(c.total)} <span class="muted">· ${c.listed} of ${c.count} listed</span></span></div>
      <div class="panel-body">${state.buffs.kits[id].source ? `<p class="kit-note">From: ${esc(state.buffs.kits[id].source)}</p>` : ""}${groups}
        <form class="kit-add" data-kit="${id}"><input list="all-names" placeholder="Add an item to the ${esc(state.buffs.kits[id].label)} list" aria-label="Add an item">
          <button type="submit">Add</button></form>
        ${(state.kitEdits[id]?.add?.length || state.kitEdits[id]?.remove?.length) ? `<button type="button" class="kit-reset" data-kit-reset="${id}">Back to the default list</button>` : ""}
      </div></div>`;
  }).join("");
  if (!$("#all-names").options.length) {
    $("#all-names").innerHTML = [...state.byName.keys()].sort().map((n) => `<option value="${esc(n)}">`).join("");
  }
  const k = new URLSearchParams(location.hash.slice(1)).get("k");
  if (k && $("#kit-" + k)) $("#kit-" + k).scrollIntoView({ block: "start" });
  refreshWowhead();
}

// ---------------------------------------------------------------- darkmoon faire

// this month's Faire (local time): set up from the first Friday, open the Monday after through that Sunday.
// null when it isn't up, unless forced (#...&dmf=1, to check the panel any time)
function dmfWindow(now = new Date(), force = false) {
  const y = now.getFullYear(), m = now.getMonth();
  const fri = 1 + ((5 - new Date(y, m, 1).getDay() + 7) % 7);
  const setup = new Date(y, m, fri), open = new Date(y, m, fri + 3), close = new Date(y, m, fri + 10);
  if (!force && (now < setup || now >= close)) return null;
  return { setup: now < open, open, last: new Date(y, m, fri + 9), where: m % 2 === 0 ? "Elwynn Forest" : "Mulgore" };
}

// what n of an item cost bought cheapest first, from its price ladder; null when fewer than n are listed
function buyCost(r, n) {
  if ((r.qty || 0) < n || r.min == null) return null;
  const L = r.listings || [];
  const steps = !L.length ? [[r.min, n]] : L[0].length === 2 ? L
    : L.filter((l) => l[0]).map(([buy, , stack, , k]) => [buy / stack, stack * k]).sort((a, b) => a[0] - b[0]);
  let left = n, cost = 0;
  for (const [each, q] of steps) {
    const t = Math.min(left, q);
    cost += each * t;
    left -= t;
    if (!left) return cost;
  }
  return null;
}

function renderDmf() {
  const force = new URLSearchParams(location.hash.slice(1)).get("dmf") === "1";
  const w = dmfWindow(new Date(), force);
  const list = state.dmf.turnins || [];
  $("#h-dmf").hidden = !w || !list.length;
  $("[data-jump=h-dmf]").hidden = $("#h-dmf").hidden;
  if ($("#h-dmf").hidden) return;
  const dd = (d) => d.toLocaleDateString(undefined, { weekday: "short", month: "short", day: "numeric" });
  $("#h-dmf .hint").textContent = (w.setup ? `Setting up in ${w.where}: opens ${dd(w.open)}` : `Open in ${w.where} through ${dd(w.last)}`)
    + " · tickets per silver, buying one turn-in's worth at the lowest buyouts";

  const rows = list.map(([name, n, tickets, npc, cat, lvl, stop]) => {
    const r = state.byName.get(name);
    const cost = r ? buyCost(r, n) : null;
    return { name, n, tickets, npc, cat, lvl, stop, r, cost, rate: cost ? tickets / (cost / 100) : null };
  });
  rows.sort((a, b) => (b.rate ?? -1) - (a.rate ?? -1));
  const best = rows.filter((x) => x.rate).slice(0, 3);
  const line = (x) => {
    const what = `${x.n} for ${x.tickets} ticket${x.tickets === 1 ? "" : "s"} · ${esc(x.npc)} (${esc(x.cat)})`;
    if (!x.r || !x.cost) return `<tr class="missing"><td class="name">${x.r ? whLink(x.r, esc(x.name)) : esc(x.name)}<span class="sub">${what}</span></td>
      <td class="num" colspan="2"><span class="muted">${x.r ? `only ${(x.r.qty || 0).toLocaleString()} listed` : "not listed"}</span></td><td class="hide-s"></td><td class="hide-s"></td></tr>`;
    return `<tr data-key="${esc(x.r.key)}"${best.includes(x) ? ' class="best"' : ""}>
      <td class="name">${whLink(x.r, esc(x.name))}<span class="sub">${what}</span></td>
      <td class="num">${cellLabel("Tickets / silver", `<span class="rate">${x.rate.toFixed(2)}</span>`)}</td>
      <td class="num">${cellLabel("Turn-in costs", money(x.cost))}</td>
      <td class="num hide-s">${cellLabel("Per ticket", money(x.cost / x.tickets))}</td>
      <td class="num hide-s">${cellLabel("Level · rep cutoff", `${x.lvl} · ${x.stop ? x.stop.toLocaleString() : "none"}`)}</td></tr>`;
  };
  $("#h-dmf .panel-body").innerHTML = `<table class="rows"><tbody>${rows.map(line).join("")}</tbody></table>
    <p class="empty-note">Each turn-in gives 100 Faire reputation, and its quest disappears for good at the cutoff (players
    report a turn-in that would take you past it is refused, and the 5-ticket intro quest gives 50), so the cheap
    low tiers run out first. Turn-ins need no profession.</p>`;
  clip($("#h-dmf .panel-body"), 8);
}

// ---------------------------------------------------------------- farm

// materials from farming.json that are on the auction house: { r: row, info }
function farmRows() {
  const out = [];
  for (const [name, info] of Object.entries(state.farm.items || {})) {
    const r = state.byName.get(name);
    if (r) out.push({ r, info });
  }
  return out;
}

// Wowhead's interactive zone map (herb and ore nodes, NPCs) and an item's own page (drop and gather sources)
const zoneMap = (z) => { const lv = state.farm.zones[z]; return lv && lv[2] ? `https://www.wowhead.com/${WOWHEAD}/zone=${lv[2]}` : null; };
const mapLink = (href, text = "Map ›") => href ? `<a class="map" href="${href}" target="_blank" rel="noopener">${text}</a>` : "";

function zonesText(info, n) {
  if (!info.zones?.length) return info.note || "";
  const z = info.zones.slice(0, n).join(", ");
  return info.zones.length > n ? z + "…" : z;
}

// the known farm spots in one zone, for its card
function spotsIn(z) {
  const lines = [];
  for (const m of z.mats) for (const [zone, where] of m.info.spots || []) {
    if (zone === z.name) lines.push(`<li><b>${esc(m.r.name)}</b>: ${esc(where)}</li>`);
  }
  return lines.length ? `<ul class="spots">${lines.join("")}</ul>` : "";
}

function renderFarm() {
  const lvl = +$("#f-lvl").value || null;
  $$("#f-how button").forEach((b) => b.classList.toggle("on", b.dataset.how === state.how));
  const mats = farmRows().filter((m) => m.r.market && m.info.how !== "disenchant" && (!state.how || m.info.how === state.how));
  const zones = new Map();
  for (const m of mats) for (const z of m.info.zones) {
    if (!zones.has(z)) zones.set(z, { name: z, lv: state.farm.zones[z] || null, mats: [], total: 0 });
    const e = zones.get(z);
    e.mats.push(m);
    e.total += m.r.market;
  }
  let list = [...zones.values()];
  if (lvl) list = list.filter((z) => !z.lv || z.lv[0] <= lvl + 2);
  list.sort((a, b) => b.total - a.total);
  $("#f-zones").innerHTML = list.length ? list.map((z) => {
    z.mats.sort((a, b) => (b.r.vs > 0.05) - (a.r.vs > 0.05) || b.r.market - a.r.market);
    const fit = lvl && z.lv && lvl >= z.lv[0] && lvl <= z.lv[1] + 3;
    return `<div class="panel zone${fit ? " fit" : ""}">
      <div class="panel-head"><h3>${esc(z.name)}</h3><span class="lv">${z.lv ? `Level ${z.lv[0]}–${z.lv[1]}` : ""}</span>
        ${grindZoneId(z.name) ? `<a class="map" href="${mapHref(grindZoneId(z.name))}">Map ›</a>` : mapLink(zoneMap(z.name))}
        <span class="total">${money(z.total)} <span class="muted">for one of each</span></span></div>
      <div class="panel-body">${rowsTable(z.mats.slice(0, 6).map((m) => m.r), [
        [(r) => money(r.market)],
        [(r) => pct(r.vs, "gain")],
      ], "")}${z.mats.length > 6 ? `<p class="empty-note">+ ${z.mats.length - 6} more</p>` : ""}${spotsIn(z)}</div></div>`;
  }).join("") : '<p class="empty-note">No zones match.</p>';

  const dust = farmRows().filter((m) => m.info.how === "disenchant" && m.r.market).sort((a, b) => b.r.market - a.r.market);
  $("#f-dust .panel-body").innerHTML = rowsTable(dust.map((m) => m.r), [
    [(r) => esc(state.farm.items[r.name].note || ""), "where hide-s"],
    [(r) => money(r.market)],
    [(r) => pct(r.vs, "gain")],
  ], "No enchanting materials in this scan.");
  refreshWowhead();
}

// ---------------------------------------------------------------- farm maps (grind.json, from tools/grind.py)

async function loadGrind() {
  if (!state.grind) state.grind = await getJSON("grind.json").catch(() => ({ items: {}, mobs: {}, zones: {} }));
  return state.grind;
}
function grindZoneId(name) {
  for (const [id, z] of Object.entries(state.grind?.zones || {})) if (z.n === name) return id;
  return null;
}
const mapHref = (zid, iid) => "#" + new URLSearchParams({ v: "map", z: zid, ...(iid ? { i: iid } : {}) });
// zones where one material has mob spots or nodes: [{ id, name, mobs, nodes }]
function grindZonesFor(iid) {
  const out = [];
  for (const [id, z] of Object.entries(state.grind?.zones || {})) {
    const mobs = Object.values(z.mobs).filter((m) => iid in m.i).length;
    const nodes = (z.nodes[iid] || []).length;
    if (mobs || nodes) out.push({ id, name: z.n, mobs, nodes });
  }
  return out.sort((a, b) => b.mobs - a.mobs || b.nodes - a.nodes);
}

const NODE_COLORS = ["#5fd35f", "#f0a33c", "#4c9cf0", "#e86fd0", "#e8e05a", "#58d6d0", "#f07070", "#b08cff", "#ffffff", "#9d9d9d"];
const MX = 7.72, MY = 5.15, MR = 6.4;   // map percent -> picture pixels (772 x 515)

async function renderMap(p) {
  const g = await loadGrind();
  const zid = p.get("z"), only = p.get("i");
  const z = g.zones[zid];
  if (!z) { $("#m-name").textContent = "No map for this zone"; $("#m-items").innerHTML = ""; $("#m-svg").innerHTML = ""; return; }
  const market = (iid) => state.byName.get(g.items[iid]?.n)?.market ?? null;
  const lv = state.farm.zones[z.n];
  $("#m-name").textContent = z.n;
  $("#m-meta").textContent = [lv ? `Level ${lv[0]}–${lv[1]}` : "", "materials worth farming here, priced from the last scan"].filter(Boolean).join(" · ");

  // the filter: every material found here, dearest first
  const ids = [...new Set([...Object.values(z.mobs).flatMap((m) => Object.keys(m.i)), ...Object.keys(z.nodes)])]
    .sort((a, b) => (market(b) ?? 0) - (market(a) ?? 0));
  $("#m-items").innerHTML = `<button type="button" data-i=""${only ? "" : ' class="on"'}>All</button>` +
    ids.map((i) => `<button type="button" data-i="${i}"${only === i ? ' class="on"' : ""}>${esc(g.items[i].n)} <span class="muted">${moneyText(market(i))}</span></button>`).join("");

  // mobs, best value per kill first
  const mobs = Object.entries(z.mobs).filter(([, m]) => !only || only in m.i).map(([nid, m]) => {
    let value = 0, unknown = false;
    for (const [i, rate] of Object.entries(m.i)) {
      if (rate == null) unknown = true; else value += (rate / 100) * (market(i) ?? 0);
    }
    return { nid, mob: g.mobs[nid], m, value, unknown };
  }).sort((a, b) => b.value - a.value || a.unknown - b.unknown);
  mobs.forEach((x, n) => (x.n = n + 1));
  const nodes = Object.entries(z.nodes).filter(([i]) => !only || only === i);
  const color = (i) => NODE_COLORS[ids.indexOf(i) % NODE_COLORS.length];

  $("#m-img").hidden = !z.map;
  $("#m-wrap").hidden = !z.map;
  $("#m-nomap").hidden = !!z.map;
  if (z.map) $("#m-img").src = `maps/${zid}.jpg`;
  $("#m-svg").innerHTML =
    nodes.map(([i, pts]) => pts.map(([x, y]) => `<circle class="node" data-i="${i}" cx="${(x * MX).toFixed(1)}" cy="${(y * MY).toFixed(1)}" r="3.2" fill="${color(i)}"/>`).join("")).join("") +
    mobs.map((x) => (x.m.w || []).map((path) => `<polyline class="path" data-m="${x.nid}" points="${path.map(([px, py]) => `${(px * MX).toFixed(1)},${(py * MY).toFixed(1)}`).join(" ")}"/>`).join("")).join("") +
    mobs.slice().reverse().map((x) => x.m.c.map(([cx, cy, r]) => `<g class="spot" data-m="${x.nid}"><circle cx="${(cx * MX).toFixed(1)}" cy="${(cy * MY).toFixed(1)}" r="${Math.max(10, r * MR).toFixed(1)}"/>
      <text x="${(cx * MX).toFixed(1)}" y="${(cy * MY).toFixed(1)}">${x.n}</text></g>`).join("")).join("");

  const wh = (nid) => `https://www.wowhead.com/${WOWHEAD}/npc=${nid}`;
  $("#m-mobs .panel-body").innerHTML = mobs.length ? `<table class="rows"><tbody>${mobs.map((x) => `<tr data-m="${x.nid}">
      <td class="star-col"><span class="num-badge">${x.n}</span></td>
      <td class="name"><a href="${wh(x.nid)}" target="_blank" rel="noopener">${esc(x.mob.n)}</a>${x.mob.e ? '<span class="tag">elite</span>' : ""}
        <span class="sub">Level ${x.mob.l[0]}${x.mob.l[1] !== x.mob.l[0] ? "–" + x.mob.l[1] : ""} · ${Object.entries(x.m.i).map(([i, r]) =>
          `${esc(g.items[i].n)} ${r == null ? (g.items[i].how === "skin" ? "(skin)" : "(chance unknown)") : r + "%"}`).join(", ")}
          ${!z.map ? ` · at ${x.m.c.map((c) => `${c[0]}, ${c[1]}`).join("; ")}` : ""}</span></td>
      <td class="num">${cellLabel("Per kill", x.value ? money(x.value) : '<span class="muted">?</span>')}</td>
      <td class="num hide-s">${cellLabel("Spawns", x.m.c.reduce((s, c) => s + c[3], 0))}</td></tr>`).join("")}</tbody></table>`
    : '<p class="empty-note">No mobs here drop the materials on the Farm list.</p>';
  $("#m-nodes").hidden = !nodes.length;
  $("#m-nodes .panel-body").innerHTML = `<table class="rows"><tbody>${nodes.map(([i, pts]) => {
    const r = state.byName.get(g.items[i].n);
    return `<tr${r ? ` data-key="${esc(r.key)}"` : ""}><td class="name"><span class="sw" style="background:${color(i)}"></span>${r ? whLink(r, esc(r.name)) : esc(g.items[i].n)}
      <span class="sub">${HOW[g.items[i].how]} · ${pts.length} nodes</span></td>
      <td class="num">${cellLabel("Market", money(market(i)))}</td></tr>`;
  }).join("")}</tbody></table>`;
  refreshWowhead();
}

// ---------------------------------------------------------------- characters (data/characters.json, dungeons.json)

// inventory slot -> OneForAll's BiS slot name, in paper-doll order
const GEAR_SLOTS = [[1, "head"], [2, "neck"], [3, "shoulder"], [15, "back"], [5, "chest"], [9, "wrist"], [10, "hands"], [6, "waist"],
  [7, "legs"], [8, "feet"], [11, "finger1"], [12, "finger2"], [13, "trinket1"], [14, "trinket2"], [16, "weapon"], [17, "offhand"], [18, "ranged"]];
const SLOT_LABEL = { head: "Head", neck: "Neck", shoulder: "Shoulder", back: "Back", chest: "Chest", wrist: "Wrist", hands: "Hands",
  waist: "Waist", legs: "Legs", feet: "Feet", finger1: "Ring", finger2: "Ring", trinket1: "Trinket", trinket2: "Trinket",
  weapon: "Main hand", offhand: "Off hand", ranged: "Ranged" };
const PAIR = { finger1: 12, finger2: 11, trinket1: 14, trinket2: 13 };   // the other ring / trinket slot

// a quest or source of this faction (dungeons.json says "Both" for quests of both sides, quests.json says A / H / "")
const mine = (faction, c) => !faction || faction === "Both" || faction === c.faction;
const SIDE = { A: "Alliance", H: "Horde" };
// the game's class bits (a quest's class mask; 0 = every class)
const CLASS_BIT = { WARRIOR: 1, PALADIN: 2, HUNTER: 4, ROGUE: 8, PRIEST: 16, SHAMAN: 64, MAGE: 128, WARLOCK: 256, DRUID: 1024 };

async function loadChars() {
  if (!state.chars) state.chars = await getJSON("data/characters.json").catch(() => ({ chars: [], bis: {}, names: {} }));
  if (!state.myPlan) state.myPlan = await getJSON("plan.json").catch(() => ({}));   // your own gear plan, by class
  if (!state.enchants) state.enchants = await getJSON("enchants.json").catch(() => ({ bis: {}, info: {}, text: {} }));
  if (!state.dungeons) {
    state.dungeons = (await getJSON("dungeons.json").catch(() => ({ dungeons: [] }))).dungeons;
    // item id -> where it comes from: [{ d: dungeon, boss } | { d, quest } | { d, trash: true }]
    const src = (state.itemSrc = new Map());
    const add = (id, s) => { if (!src.has(id)) src.set(id, []); src.get(id).push(s); };
    for (const d of state.dungeons) {
      const lo = +((d.level || "").match(/\d+/) || [0])[0] || null;
      for (const b of d.bosses || []) for (const l of b.loot || []) add(l[0], { d: d.name, boss: b.name, lv: lo, chance: l[4] === false ? null : l[4] });
      for (const q of d.quests || []) for (const l of q.rewardItems || []) add(l[0], { d: d.name, quest: q.name, faction: q.faction, lv: q.level || lo });
      for (const l of d.trash || []) add(l[0], { d: d.name, trash: true, lv: lo });
    }
    // where the other BiS items come from: crafted, PvP, reputation, Reals, vendor, mob, chest, world drop
    state.sources = await getJSON("sources.json").catch(() => ({}));
    // quests outside dungeons that reward a BiS item (quests.json, from OneForAll's quest rewards)
    state.quests = await getJSON("quests.json").catch(() => ({ items: {}, quests: {} }));
    state.qDungeon = new Map();
    for (const d of state.dungeons) for (const q of d.quests || []) state.qDungeon.set(q.id, d.name);
    for (const [id, it] of Object.entries(state.quests.items)) for (const qid of it.quests) {
      const q = state.quests.quests[qid];
      if (!q || state.qDungeon.has(qid)) continue;   // dungeon quests are in already
      const g = q.givers[0];
      add(+id, { quest: q.name, qid, faction: SIDE[q.side], zone: g?.zone, lv: it.req || q.level });
    }
  }
  return state.chars;
}

function itemInfo(id) {
  const r = state.byKey.get(String(id));
  const n = state.chars?.names?.[id];
  const src = state.sources?.[id];
  let name = r?.name || n?.[0] || src?.name, q = r?.quality ?? n?.[1] ?? src?.q;
  if (!name) for (const d of state.dungeons || []) {
    for (const b of d.bosses || []) for (const l of b.loot || []) if (l[0] === id) { name = l[1]; q = l[3]; }
    if (name) break;
  }
  return { id, r, name: name || `item ${id}`, q: q ?? 1 };
}
// an item: our own page when it's on the AH, else Wowhead
function itemA(id, name, q) {
  const i = itemInfo(id);
  name = name || i.name; q = q ?? i.q;
  return i.r ? `<a href="#${new URLSearchParams({ r: state.realm.slug, item: i.r.key })}" data-wowhead="item=${id}&domain=${WOWHEAD}" class="rq${q}">${esc(name)}</a>`
    : `<a href="https://www.wowhead.com/${WOWHEAD}/item=${id}" target="_blank" rel="noopener" data-wowhead="item=${id}&domain=${WOWHEAD}" class="rq${q}">${esc(name)}</a>`;
}

// required level: the AH's, else QuestieDB's (BiS names list), else a guess from where it comes from (a quest's level,
// a dungeon's lowest level), else 60: the lists are pre-raid gear
function itemReq(id) {
  const mirror = state.sources?.[id]?.mirror;   // the other side's version has the same level
  const known = state.byKey.get(String(id))?.req || state.chars?.names?.[id]?.[2] || (mirror && state.chars?.names?.[mirror]?.[2]);
  if (known) return known;
  const lv = (state.itemSrc.get(id) || []).map((s) => s.lv).filter(Boolean);
  return lv.length ? Math.min(...lv) : 60;
}
const SOON = 3;   // upgrades up to this many levels above you count as "for your level"

// faction gear in your side's version: the lists name one side's piece (Theramore Pauldrons), a Horde character gets
// the Horde one (Darkspear Pauldrons) - sources.json's side / mirror
function sideId(id, c) {
  const s = state.sources?.[id];
  return s?.mirror && s.side && s.side !== c.faction?.[0] ? s.mirror : id;
}
// the BiS list of one slot for a spec, as positive ids, your side's versions
const bisList = (c, spec, slot) => [...new Set((state.chars.bis?.[c.class]?.[spec]?.[slot] || []).map((x) => sideId(Math.abs(+x), c)))];

// gear you have but don't wear: item id -> "bags" | "bank" (the bank as of your last visit there)
function carried(c) {
  if (!c._carried) {
    c._carried = new Map();
    for (const [where, list] of [["bank", c.bank], ["bags", c.bags]]) for (const x of list || []) c._carried.set(x[0], where);
  }
  return c._carried;
}
// your best place on a slot's list, worn or carried: { at (list.length when nothing you have is on it), id, where }
// (where = "bags" / "bank" when a piece you carry beats what you wear)
function bestOwned(c, list, inv, slot) {
  const worn = c.gear[inv]?.[0];
  const other = PAIR[slot] ? c.gear[PAIR[slot]]?.[0] : null;   // the ring / trinket on your other slot
  let at = worn != null && list.includes(worn) ? list.indexOf(worn) : list.length, id = worn ?? null, where = null;
  for (const [cid, w] of carried(c)) {
    const i = list.indexOf(cid);
    if (cid !== other && i >= 0 && i < at) { at = i; id = cid; where = w; }
  }
  return { at, id, where };
}

// the spec whose list your gear matches best (wearing the BiS pick counts most)
function guessSpec(c) {
  const specs = Object.keys(state.chars.bis?.[c.class] || {});
  let best = specs[0], top = -1;
  for (const s of specs) {
    let score = 0;
    for (const [inv, slot] of GEAR_SLOTS) {
      const i = bisList(c, s, slot).indexOf(c.gear[inv]?.[0]);
      if (i >= 0) score += 1 / (i + 1);
    }
    if (score > top) { top = score; best = s; }
  }
  return best;
}

// how you get an item, the most reasonable way first: { k, ...details }. k = dungeon | quest (itemSrc), then
// sources.json's craft | pvp | rep | reals | vendor | mob | chest | world, else unknown
function srcOf(id, c) {
  const its = (state.itemSrc.get(id) || []).filter((s) => mine(s.faction, c));
  if (its.some((s) => s.boss || s.trash)) return { k: "dungeon" };
  if (its.some((s) => s.quest)) return { k: "quest" };
  const s = state.sources?.[id] || { k: "unknown" };
  // a battleground faction's item: the label of your side's faction
  return s.k === "pvp" && typeof s.how === "object" ? { ...s, how: s.how[c.faction?.[0]] || s.how.any || Object.values(s.how)[0] } : s;
}
const SRC_LABEL = { craft: "Crafted", pvp: "PvP", rep: "Reputation", reals: "Undermine Reals", vendor: "Vendor", mob: "Mob drop",
  chest: "Container", world: "World drop", unknown: "Source unknown" };

// the materials of a crafted item at today's lowest AH prices: { cost (copper), missing: [names not on the AH] }
function matsCost(x) {
  let cost = 0;
  const missing = [];
  for (const [id, n, name] of x.mats || []) {
    const p = state.byKey.get(String(id))?.min;
    if (p == null) missing.push(name); else cost += p * n;
  }
  return { cost, missing };
}

// the upgrade filters: PvP, world drops, and items you could only buy above the price cap (crafted: the materials)
function hiddenUp(id, c) {
  const s = srcOf(id, c);
  if (s.k === "pvp" && $("#c-nopvp").checked) return true;
  if (s.k === "world" && $("#c-noworld").checked) return true;
  const cap = +$("#c-maxg").value;
  if (!cap) return false;
  if (s.k === "craft") { const m = matsCost(s); return m.cost > cap * 10000; }
  if (["world", "unknown", "chest"].includes(s.k) || (s.k === "mob" && s.boe)) {
    const p = state.byKey.get(String(id))?.min;
    return p != null && p > cap * 10000;
  }
  return false;
}

// a short label for where an item comes from (dungeon and quest items have their own text already)
function srcTag(id, c) {
  const s = srcOf(id, c);
  if (s.k === "dungeon" || s.k === "quest") return "";
  const cls = s.k === "pvp" || s.k === "world" ? "tag warn" : "tag";
  const title = s.k === "pvp" ? s.how : s.k === "rep" ? `${s.faction} ${s.standing}${s.vendor ? ` · ${s.vendor}${s.zone ? `, ${s.zone}` : ""}` : ""}`
    : s.k === "reals" ? `${s.price} Tarnished Undermine Reals at Pix Xizzix, Booty Bay` : s.k === "mob" ? `${s.npc}${s.rank ? ` (${s.rank})` : ""}`
    : s.k === "vendor" ? s.npc : s.k === "craft" ? `${s.prof} ${s.skill ?? ""}` : "";
  return `<span class="${cls}" title="${esc(title)}">${SRC_LABEL[s.k]}</span>`;
}

// the line under a crafted / PvP / rep / Reals / mob item: what it takes
function srcLine(id, c) {
  const s = srcOf(id, c);
  if (s.k === "craft") {
    const m = matsCost(s);
    return `<details class="mats"><summary>${esc(s.prof)} ${s.skill ?? ""} · materials ${m.cost ? `~${money(m.cost)}` : "?"}${m.missing.length ? ` + ${m.missing.length} not on the AH` : ""}</summary>
      <ul>${s.mats.map(([mid, n, name]) => { const p = state.byKey.get(String(mid))?.min; return `<li>${n} × ${itemA(mid, name)} <span class="muted">${p != null ? money(p * n) : "not on the AH"}</span></li>`; }).join("")}</ul>
      ${s.pattern ? `<p class="small muted">${esc(s.pattern)}${s.patternFrom ? `: ${esc(s.patternFrom)}` : ""} · the rarer the pattern, the fewer crafters</p>` : ""}</details>`;
  }
  if (s.k === "pvp") return `<span class="src">${esc(s.how)}</span>`;
  if (s.k === "rep") return `<span class="src">${esc(s.faction)} ${esc(s.standing)}${s.vendor ? ` · ${esc(s.vendor)}${s.zone ? `, ${esc(s.zone)}` : ""}` : ""}</span>`;
  if (s.k === "reals") return `<span class="src">${s.price} Tarnished Undermine Reals · Pix Xizzix, Booty Bay</span>`;
  if (s.k === "mob") return `<span class="src">${whA("npc", s.id, s.npc)}${s.rank ? ` (${esc(s.rank)})` : ""}</span>`;
  if (s.k === "vendor") return `<span class="src">sold by ${esc(s.npc)}</span>`;
  return "";
}

// reputation gear on your BiS lists that beats what you wear, by faction: [{ faction, bg, top, items: [{ id, g, standing }] }]
// (bg = a battleground faction, gained in that battleground); best place on a list first
const STANDINGS = ["Friendly", "Honored", "Revered", "Exalted"];
function repUpgrades(c, spec, high) {
  const by = new Map();
  const seen = new Set();
  for (const [, slot] of GEAR_SLOTS) for (const id of bisList(c, spec, slot)) {
    const s = state.sources?.[id];
    const rep = s?.rep?.[c.faction?.[0]] || s?.rep?.any;
    if (!rep || seen.has(id) || hiddenUp(id, c)) continue;
    const g = itemGain(c, spec, id, high);
    if (!g) continue;
    seen.add(id);
    const [faction, standing] = rep;
    if (!by.has(faction)) by.set(faction, { faction, bg: s.k === "pvp", items: [] });
    by.get(faction).items.push({ id, g, standing });
  }
  const out = [...by.values()];
  for (const f of out) {
    f.items.sort((a, b) => a.g.rank - b.g.rank || b.g.gain - a.g.gain);
    f.top = f.items[0].g.rank;
    f.need = f.items.reduce((m, x) => Math.max(m, STANDINGS.indexOf(x.standing)), 0);
  }
  return out.sort((a, b) => a.top - b.top || b.items.length - a.items.length);
}

// per slot: { slot, inv, worn, rank, ups: [ids ranked above what you wear] }; plus every upgrade id in one set
function upgrades(c, spec, high) {
  const all = new Set();
  const rows = GEAR_SLOTS.map(([inv, slot]) => {
    const list = bisList(c, spec, slot);
    const worn = c.gear[inv] || null;
    const other = PAIR[slot] ? c.gear[PAIR[slot]]?.[0] : null;
    const rank = worn ? list.indexOf(worn[0]) : -1;
    // above the best piece you have (worn or carried), and not one you carry already
    const own = bestOwned(c, list, inv, slot);
    const better = list.slice(0, own.at).filter((id) => id !== other && !carried(c).has(id));
    const ups = (high ? better : better.filter((id) => itemReq(id) <= (c.level || 60) + SOON)).filter((id) => !hiddenUp(id, c));
    const later = better.filter((id) => !ups.includes(id)).map(itemReq).filter(Boolean);
    ups.forEach((id) => all.add(id));
    return { slot, inv, worn, rank, size: list.length, ups, next: later.length ? Math.min(...later) : null,
      bag: own.where ? { id: own.id, rank: own.at, where: own.where } : null };
  });
  return { rows, all };
}

function whereFrom(id, c) {
  const out = [];
  const r = state.byKey.get(String(id));
  if (r && r.min != null) out.push(`AH ${moneyText(r.min)}`);
  for (const s of (state.itemSrc.get(id) || []).filter((s) => mine(s.faction, c)).slice(0, 2)) {
    out.push(s.boss ? `${s.d}: ${s.boss}${s.chance != null ? ` ${s.chance}%` : ""}` : s.quest ? `quest “${s.quest}”${s.d || s.zone ? ` (${s.d || s.zone})` : ""}` : `${s.d} trash`);
  }
  return out;
}

// Wowhead's Forever pages (they open in a browser; only scripts are refused)
const whf = (type, id) => `https://www.wowhead.com/forever/${type}=${id}`;
const whA = (type, id, text) => `<a href="${whf(type, id)}" target="_blank" rel="noopener">${esc(text)}</a>`;

// a slot's enchant against the spec's BiS enchant: html, or "" when the slot has no BiS enchant
function enchantLine(c, spec, x) {
  const want = state.enchants.bis?.[c.class]?.[spec]?.[x.slot];
  if (!want || !x.worn) return "";
  const have = x.worn[3] || 0;
  const info = state.enchants.info[want] || {};
  const name = info.name || info.text || `enchant ${want}`;
  if (have === want) return `<span class="ench ok">✓ ${esc(info.text || name)}</span>`;
  const now = have ? esc(state.enchants.text[have] || `enchant ${have}`) : "no enchant";
  return `<span class="ench">${now} → ${info.spell ? whA("spell", info.spell, name) : esc(name)}${info.text && info.name ? ` <span class="muted">(${esc(info.text)})</span>` : ""}</span>`;
}

// how much one item would improve the character: the best slot it fits, by how far up the list it moves you
// (0..1: from the bottom of the list or an empty slot to its BiS = 1); null when it's no upgrade
function itemGain(c, spec, id, high) {
  if (!high && itemReq(id) > (c.level || 60) + SOON) return null;
  if (carried(c).has(id)) return null;   // you have it: the "in your bags" lines say so
  let best = null;
  for (const [inv, slot] of GEAR_SLOTS) {
    const list = bisList(c, spec, slot);
    const at = list.indexOf(id);
    if (at < 0) continue;
    if (PAIR[slot] && c.gear[PAIR[slot]]?.[0] === id) continue;
    const cur = bestOwned(c, list, inv, slot).at;   // a better piece in your bags counts as had
    if (at >= cur) continue;
    const gain = (cur - at) / list.length;
    if (!best || gain > best.gain) best = { gain, slot, rank: at, size: list.length };
  }
  return best;
}

const ASSUMED = 10;   // % when OneForAll has no drop chance for a boss item
// every dungeon you can run, ranked by expected upgrade per run: [{ d, exp, any, loot: [...], quests: [...] }]
function farmPlan(c, spec, high) {
  const done = new Set(c.completed || []);
  const lvl = c.level || 1;
  const out = [];
  for (const d of state.dungeons) {
    const lo = +((d.level || "").match(/\d+/) || [0])[0];
    if (lo > lvl + 2) continue;
    const loot = [];
    for (const b of d.bosses || []) for (const l of b.loot || []) {
      const g = itemGain(c, spec, l[0], high);
      if (g) loot.push({ id: l[0], name: l[1], q: l[3], boss: b.name, npc: b.npcID, rare: b.rare, chance: l[4] === false ? null : l[4], ...g });
    }
    for (const l of d.trash || []) {
      const g = itemGain(c, spec, l[0], high);
      if (g && l[4] !== false && l[4] >= 1) loot.push({ id: l[0], name: l[1], q: l[3], boss: "trash", chance: l[4], ...g });
    }
    const quests = (d.quests || []).filter((q) => (mine(q.faction, c)) && !done.has(q.id)).flatMap((q) =>
      (q.rewardItems || []).map((l) => ({ q, id: l[0], name: l[1], qual: l[2], g: itemGain(c, spec, l[0], high) })).filter((x) => x.g));
    let exp = 0, none = 1;
    for (const x of loot) {
      const p = (x.chance ?? ASSUMED) / 100;
      exp += p * x.gain;
      none *= 1 - p;
    }
    if (!loot.length && !quests.length) continue;
    out.push({ d, exp, any: 1 - none, loot: loot.sort((a, b) => b.gain * (b.chance ?? ASSUMED) - a.gain * (a.chance ?? ASSUMED)), quests,
      bis: loot.filter((x) => x.rank === 0).length + quests.filter((x) => x.g.rank === 0).length });
  }
  return out.sort((a, b) => (b.exp + 0.3 * b.quests.reduce((s, x) => s + x.g.gain, 0)) - (a.exp + 0.3 * a.quests.reduce((s, x) => s + x.g.gain, 0)));
}

// a quest's prerequisite chain against the finished quests: { steps, done, total, next }
function chainOf(q, c) {
  if (!q.chain?.length) return null;
  const finished = new Set(c.completed || []);
  const inLog = new Set((c.quests || []).map((x) => x.id));
  const steps = q.chain.filter((st) => st.id !== q.id).map((st) => ({ ...st, done: finished.has(st.id), log: inLog.has(st.id) }));
  if (!steps.length) return null;
  const req = steps.filter((st) => !st.optional);
  return { steps, done: req.filter((st) => st.done).length, total: req.length, next: req.find((st) => !st.done) || null };
}

// the plan page: every dungeon ranked (no d), or one dungeon's upgrades by boss, quest rewards, quests and chains, keys
async function renderPlan(p) {
  const data = await loadChars();
  const c = (data.chars || []).find((x) => x.guid === p.get("c")) || (data.chars || [])[0];
  if (!c) { $("#p-name").textContent = "No characters yet"; $("#p-body").innerHTML = ""; return; }
  let spec = null;
  try { spec = localStorage.getItem("ahb.spec." + c.guid); } catch (_) { /* storage is optional */ }
  const specs = Object.keys(data.bis?.[c.class] || {});
  if (!specs.includes(spec)) spec = guessSpec(c);
  const high = $("#c-high").checked;
  const plan = farmPlan(c, spec, high);
  const href = (d) => "#" + new URLSearchParams({ v: "plan", c: c.guid, ...(d ? { d } : {}) });
  const dname = p.get("d");
  const pct = (x) => (x == null ? `~${ASSUMED}%` : `${x}%`);
  const rankTag = (g) => g.rank === 0 ? '<span class="rank bis">BiS</span>' : `<span class="rank">#${g.rank + 1} of ${g.size}</span>`;

  if (!dname) {
    $("#p-name").textContent = `Farm plan · ${c.name}`;
    $("#p-meta").textContent = `${spec} · level ${c.level} · upgrades = items higher on OneForAll's BiS list than what you wear${high ? "" : ", wearable within 3 levels"}`;
    $("#p-body").innerHTML = `<div class="panel"><div class="panel-body"><table class="rows"><tbody>${plan.map((x, i) => `<tr>
        <td class="star-col"><span class="num-badge">${i + 1}</span></td>
        <td class="name"><a href="${href(x.d.name)}">${esc(x.d.name)}</a><span class="sub">Level ${esc(x.d.level)} · ${esc(x.d.location || "")}</span></td>
        <td class="num">${cellLabel("Upgrade per run", `${Math.round(x.any * 100)}%`)}</td>
        <td class="num">${cellLabel("Boss upgrades", `${x.loot.length}${x.bis ? ` <span class="rank bis">${x.bis} BiS</span>` : ""}`)}</td>
        <td class="num hide-s">${cellLabel("Quest rewards", x.quests.length)}</td></tr>`).join("")}</tbody></table>
      <p class="empty-note">Upgrade per run: the chance a full clear drops at least one upgrade (drop chances from OneForAll; ~${ASSUMED}% where it has none). The order also weighs how big each upgrade is and the quest rewards you haven't taken.</p></div></div>`;
    refreshWowhead();
    return;
  }

  const x = plan.find((y) => y.d.name === dname);
  const d = state.dungeons.find((y) => y.name === dname);
  if (!d) { $("#p-name").textContent = "Unknown dungeon"; $("#p-body").innerHTML = ""; return; }
  $("#p-name").textContent = d.name;
  $("#p-meta").innerHTML = `Level ${esc(d.level)} · ${esc(d.location || "")} · for ${esc(c.name)} (${esc(spec)})${x ? ` · ${Math.round(x.any * 100)}% chance of an upgrade per run` : ""} · <a href="${href()}">all dungeons</a>`;

  // upgrades by boss
  const byBoss = new Map();
  for (const l of x?.loot || []) { if (!byBoss.has(l.boss)) byBoss.set(l.boss, []); byBoss.get(l.boss).push(l); }
  const bossHtml = [...byBoss.entries()].map(([boss, items]) => {
    const npc = items[0].npc;
    return `<tr><td class="name">${npc ? whA("npc", npc, boss) : esc(boss)}${items[0].rare ? '<span class="tag">rare spawn</span>' : ""}</td>
      <td><ul class="ups">${items.map((l) => `<li>${itemA(l.id, l.name, l.q)} <span class="src">${SLOT_LABEL[l.slot]}</span> ${rankTag(l)} <span class="src">${pct(l.chance)}</span></li>`).join("")}</ul></td></tr>`;
  }).join("");

  // quests: status, rewards that are upgrades, chain progress with links
  const finished = new Set(c.completed || []);
  const inLog = new Set((c.quests || []).map((q) => q.id));
  const lvl = c.level || 1;
  const qs = (d.quests || []).filter((q) => mine(q.faction, c));
  const stIcon = (id, req) => finished.has(id) ? "✓" : inLog.has(id) ? "▶" : lvl >= (req || 0) ? "○" : "·";
  const questHtml = qs.map((q) => {
    const ch = chainOf(q, c);
    const ups = (q.rewardItems || []).map((l) => ({ l, g: itemGain(c, spec, l[0], high) })).filter((y) => y.g);
    const isDone = finished.has(q.id);
    return `<li class="${isDone ? "done" : inLog.has(q.id) ? "log" : ""}"><span class="st">${stIcon(q.id, q.requires)}</span>${whA("quest", q.id, q.name)}
      <span class="muted">(${q.level}${q.requires ? `, from ${q.requires}` : ""})</span>
      ${ups.length && !isDone ? `<span class="up">↑ ${ups.map((y) => `${itemA(y.l[0], y.l[1], y.l[2])} ${rankTag(y.g)}`).join(", ")}</span>` : ""}
      ${!isDone ? `<span class="sub">${q.pickup ? `Pick up: ${esc(q.pickup)}` : ""}${q.turnin ? ` · turn in: ${esc(q.turnin)}` : ""}</span>
        ${q.objective ? `<span class="sub">${esc(q.objective)}</span>` : ""}
        ${ch ? `<div class="chain"><span class="pill">Chain: ${ch.done} of ${ch.total} steps done${ch.next ? "" : " · ready to take"}</span>
          <ol>${ch.steps.map((st) => `<li class="${st.done ? "done" : st.log ? "log" : ""}">${st.done ? "✓" : st.log ? "▶" : "○"} ${whA("quest", st.id, st.name)}${st.optional ? ' <span class="muted small">optional</span>' : ""}${ch.next && st.id === ch.next.id ? ' <span class="rank bis">next</span>' : ""}</li>`).join("")}
          <li class="${isDone ? "done" : ""}">→ ${esc(q.name)}</li></ol></div>` : ""}` : ""}</li>`;
  }).join("");

  const keys = (d.keys || []).map((k) => `<li>${k.item ? itemA(k.item, k.name) : esc(k.name)} ${k.required ? '<span class="rank">needed</span>' : '<span class="rank off">shortcut</span>'}<span class="sub">${esc(k.summary || "")}</span></li>`).join("");
  $("#p-body").innerHTML = `
    <div class="panel"><div class="panel-head"><h2>Upgrades that drop here</h2><span class="hint">Your slot, its place on the BiS list, drop chance per kill (~ = assumed)</span></div>
      <div class="panel-body">${bossHtml ? `<table class="rows gear"><tbody>${bossHtml}</tbody></table>` : '<p class="empty-note">No boss drops here are upgrades for this spec.</p>'}</div></div>
    <div class="panel"><div class="panel-head"><h2>Quests</h2><span class="hint">✓ done · ▶ in your log · ○ can take · links open Wowhead (Forever)</span></div>
      <div class="panel-body">${qs.length ? `<ul class="qs plan-qs">${questHtml}</ul>` : '<p class="empty-note">No quests for your faction here.</p>'}</div></div>
    ${keys ? `<div class="panel"><div class="panel-head"><h2>Keys</h2></div><div class="panel-body"><ul class="qs">${keys}</ul></div></div>` : ""}`;
  refreshWowhead();
}

// the Character page's tabs: overview, gear, dungeons, quest log (#...&t=, remembered in this browser)
const CTABS = ["over", "mine", "gear", "dng", "log"];
// My plan (plan.json): the pieces you picked yourself, ✓ the ones you wear or carry, and how to get the rest.
// { html, have, total }, or null when your class has no plan
function myPlan(c, spec, high) {
  const plan = state.myPlan?.[c.class];
  if (!plan) return null;
  const done = new Set(c.completed || []);
  const inLog = new Set((c.quests || []).map((q) => q.id));
  const worn = new Set(Object.values(c.gear || {}).map((g) => g?.[0]));
  const has = (id) => worn.has(id) ? "wearing it" : carried(c).has(id) ? `in your ${carried(c).get(id)}` : (plan.have || []).includes(id) ? "you have it" : "";
  // the quest that gives it: the pieces to hand in and the next step of its chain
  const questHtml = (id) => {
    const qid = state.quests.items[id]?.quests.find((x) => forMe(state.quests.quests[x], c));
    const q = state.quests.quests[qid];
    if (!q) return "";
    const steps = done.has(qid) ? [] : questSteps(qid, c, done).filter((s) => s.id !== qid);
    const next = steps[0], from = next ? next.q : q;
    const st = done.has(qid) ? "done" : inLog.has(qid) ? "in your log" : steps.length ? `chain: ${steps.length} step${steps.length > 1 ? "s" : ""} first` : "ready to take";
    return `<span class="sub">${whA("quest", qid, q.name)} <span class="rank">${st}</span></span>
      ${q.need ? `<span class="sub">Hand in: ${q.need.map(([nid, name]) => has(nid) ? `<span class="ok">✓</span> ${itemA(nid, name)}`
        : `${itemA(nid, name)}${whereFrom(nid, c).length ? ` <span class="muted">(${esc(whereFrom(nid, c)[0])})</span>` : ""}`).join(", ")}</span>` : ""}
      ${next ? `<span class="sub">${inLog.has(next.id) ? "Next, in your log:" : "Next step:"} ${whA("quest", next.id, next.q?.name || `quest ${next.id}`)}</span>` : ""}
      ${!done.has(qid) && from && giverText(from, c) ? `<span class="sub">From ${giverText(from, c)}</span>` : ""}`;
  };
  let have = 0, total = 0;
  const html = plan.slots.map((x) => {
    const inv = GEAR_SLOTS.find(([, s]) => s === x.slot)[0];
    const missing = x.items.some(([id]) => !has(id));
    const now = c.gear?.[inv];
    const items = x.items.map(([id, name, q]) => {
      const h = has(id);
      if (!x.optional) { total++; if (h) have++; }
      const quest = h ? "" : questHtml(id);
      const from = h || quest ? "" : whereFrom(id, c).join(" · ");
      return `<div class="plan-item">${h ? '<span class="ok">✓</span>' : '<span class="muted">○</span>'} ${itemA(id, name, q)}${h ? `<span class="rank bis">${h}</span>` : srcTag(id, c)}
        ${from ? `<span class="sub">${esc(from)}</span>` : ""}${quest}${h || quest || from && srcOf(id, c).k === "dungeon" ? "" : srcLine(id, c)}</div>`;
    }).join("");
    return `<tr><td class="slot">${esc(x.label || SLOT_LABEL[x.slot])}</td><td class="name">${items}${x.note ? `<span class="sub muted">${esc(x.note)}</span>` : ""}${
      missing && x.items.length === 1 && now ? `<span class="sub muted">Now wearing: ${itemA(now[0], now[1], now[2])}</span>` : ""}</td></tr>`;
  }).join("");
  // the set's questline: what each step takes, at today's lowest AH prices; steps you've done are ticked
  const chainHtml = (ch) => ch.parts.map((part) => {
    let cost = 0;
    const steps = part.steps.map((x) => {
      const ok = x.q.some((qid) => done.has(qid));
      const mats = (x.items || []).map(([id, name, n]) => {
        const own = has(id), p = state.byKey.get(String(id))?.min;
        if (!ok && !own && p != null) cost += p * n;
        const at = p != null ? money(p * n) : esc(whereFrom(id, c)[0] || "not on the AH");
        return `<span class="sub">${own && !ok ? '<span class="ok">✓</span> ' : ""}${n > 1 ? `${n} × ` : ""}${itemA(id, name)}${ok || own ? "" : ` <span class="muted">${at}</span>`}</span>`;
      }).join("");
      if (!ok && x.gold) cost += x.gold * 10000;
      const open = x.q.find((qid) => inLog.has(qid)) ?? x.q[0];
      return `<tr><td class="star-col">${ok ? '<span class="ok">✓</span>' : '<span class="muted">○</span>'}</td><td class="name">${whA("quest", open, state.quests.quests[open]?.name || `quest ${open}`)}${
        !ok && x.q.some((qid) => inLog.has(qid)) ? '<span class="rank bis">in your log</span>' : ""}${ok ? "" : `${mats}${x.gold ? `<span class="sub">Plus ${money(x.gold * 10000)} to hand in</span>` : ""}${x.how ? `<span class="sub muted">${esc(x.how)}</span>` : ""}`}</td></tr>`;
    }).join("");
    return `<h3 class="plan-part">${esc(part.title)} <span class="muted small">still to buy: about ${money(cost)}</span></h3><table class="rows up-list q-ups my-plan"><tbody>${steps}</tbody></table>`;
  }).join("");
  // by dungeon: plan pieces, questline hand-ins and steps, and the pre-raid list's top picks that beat what you wear
  // (runs: [quest ids, part, text, how many of the quests it takes when it's more than any one])
  const TOP = 4;
  const picks = new Map(plan.slots.flatMap((x) => x.items.map(([id, name, q]) => [id, { name, q }])));
  const hand = new Map((plan.chain?.parts || []).flatMap((part, i) => part.steps.filter((x) => !x.q.some((qid) => done.has(qid)))
    .flatMap((x) => (x.items || []).map(([id, name]) => [id, { name, part: i + 1 }]))));
  const runHtml = state.dungeons.map((d) => {
    const seen = new Set(), rows = [];
    const drops = [...(d.bosses || []).flatMap((b) => (b.loot || []).map((l) => [l, b.name])), ...(d.trash || []).map((l) => [l, "trash"])];
    for (const [l, boss] of drops) {
      const id = l[0];
      if (seen.has(id) || has(id)) continue;
      const g = spec ? itemGain(c, spec, id, high) : null;
      const up = g && g.rank < TOP && !hiddenUp(id, c) ? g : null;
      const w = picks.has(id) ? 0 : hand.has(id) ? 1 : up ? 2 : 3;
      if (w === 3) continue;
      seen.add(id);
      const tag = w === 0 ? '<span class="rank bis">your plan</span>' : w === 1 ? `<span class="rank bis">hand-in, part ${hand.get(id).part}</span>`
        : `<span class="rank">${SLOT_LABEL[up.slot]} #${up.rank + 1} pre-raid</span>`;
      rows.push({ w, html: `<div class="plan-item">${itemA(id, l[1], l[3])}${tag} <span class="muted small">${esc(boss)}${typeof l[4] === "number" ? ` ${l[4]}%` : ""}</span></div>` });
    }
    const steps = (plan.runs?.[d.name] || []).filter(([qs, , , n]) => qs.filter((qid) => done.has(qid)).length < (n || 1));
    if (!rows.length && !steps.length) return null;
    rows.sort((a, b) => a.w - b.w);
    return { score: rows.reduce((t, x) => t + [4, 3, 1][x.w], 0) + steps.length * 2,
      html: `<tr><td class="name"><b>${esc(d.name)}</b> <span class="muted small">${esc(d.level || "")}</span>${rows.map((x) => x.html).join("")}${
        steps.map(([, part, text]) => `<span class="sub">Questline part ${part}: ${esc(text)}</span>`).join("")}</td></tr>` };
  }).filter(Boolean).sort((a, b) => b.score - a.score);
  const runs = runHtml.length ? `<h2 class="plan-chain">By dungeon</h2><p class="empty-note">What to get where, most useful first: your plan's pieces, Shadowcraft to hand in, questline steps, and the top ${TOP} per slot on OneForAll's pre-raid ${esc(spec || "")} list that beat what you wear. The filters above apply to the pre-raid picks.</p>
    <table class="rows up-list q-ups my-plan"><tbody>${runHtml.map((x) => x.html).join("")}</tbody></table>` : "";
  const chain = plan.chain ? `<h2 class="plan-chain">Darkmantle questline</h2><p class="empty-note">${esc(plan.chain.note)} Prices are today's lowest on the AH; mats in your bags aren't tracked.</p>${chainHtml(plan.chain)}` : "";
  return { have, total, html: `<p class="empty-note">${esc(plan.note || "")}</p><table class="rows up-list q-ups my-plan"><tbody>${html}</tbody></table>${runs}${chain}` };
}

function charTab(t) {
  if (!CTABS.includes(t)) {
    try { t = localStorage.getItem("ahb.ctab"); } catch (_) { /* storage is optional */ }
    if (!CTABS.includes(t)) t = "over";
  }
  try { localStorage.setItem("ahb.ctab", t); } catch (_) { /* storage is optional */ }
  $$("#char .ctab").forEach((el) => { el.hidden = el.dataset.t !== t; });
  $$("#c-tabs a").forEach((a) => { a.classList.toggle("on", a.dataset.t === t); a.href = "#" + new URLSearchParams({ v: "char", c: $("#c-pick").value, t }); });
  return t;
}

const rankTag = (rank, size) => rank === 0 ? '<span class="rank bis">BiS</span>' : rank > 0 ? `<span class="rank">#${rank + 1} of ${size}</span>` : '<span class="rank off">not on the list</span>';

// every upgrade, biggest jump up its slot's list first: [{ id, gain, slot, rank, size, from }]
function biggestUpgrades(c, spec, high, all) {
  const out = [];
  for (const id of all) {
    const g = itemGain(c, spec, id, high);
    if (!g) continue;
    const inv = GEAR_SLOTS.find(([, s]) => s === g.slot)[0];
    const worn = c.gear[inv];
    const at = worn ? bisList(c, spec, g.slot).indexOf(worn[0]) : -1;
    // how easy it is to get: on the AH, or the best drop chance / a quest reward of your faction
    const srcs = (state.itemSrc.get(id) || []).filter((s) => mine(s.faction, c));
    const easy = (state.byKey.get(String(id))?.min != null ? 100 : 0) + Math.max(0, ...srcs.map((s) => s.quest ? 50 : s.chance ?? ASSUMED));
    out.push({ id, ...g, easy, ready: itemReq(id) <= (c.level || 60), from: !worn ? "empty" : at >= 0 ? `#${at + 1}` : "off the list" });
  }
  // biggest jump first (in steps of 5% of the list), then what you can wear now, then the easiest to get
  return out.sort((a, b) => Math.round(b.gain * 20) - Math.round(a.gain * 20) || b.ready - a.ready || b.easy - a.easy || a.rank - b.rank);
}

// a quest (quests.json) of your faction and class
const forMe = (q, c) => q && mine(SIDE[q.side], c) && (!q.classes || q.classes & (CLASS_BIT[c.class] || 0));

// the prerequisites of a quest you haven't done, first step first: [{ id, q }]. "pre1" is one-of (any done is enough,
// else yours of them is the way in: Forever lists one per faction and class), "preAll" needs every one.
function questSteps(qid, c, done, seen = new Set()) {
  const Q = state.quests.quests;
  const q = Q[qid];
  if (!q || seen.has(qid)) return [];
  seen.add(qid);
  const out = [];
  const need = [...q.preAll];
  if (q.pre1.length && !q.pre1.some((p) => done.has(p))) need.push(q.pre1.find((p) => forMe(Q[p], c)) ?? q.pre1.find((p) => Q[p]) ?? q.pre1[0]);
  for (const p of need) {
    if (done.has(p)) continue;
    out.push(...questSteps(p, c, done, seen));
    if (!out.some((s) => s.id === p)) out.push({ id: p, q: Q[p] });
  }
  return out;
}

// the Dungeon Set 1 -> 2 (T0 -> T0.5) quests: you hand in your set pieces for the new ones
const SET_UPGRADE = new Set(["An Earnest Proposition", "Just Compensation", "Anthion's Parting Words", "Saving the Best for Last"]);

// quests whose rewards beat what you wear, by the best BiS rank among them: [{ qid, q, ups: [{ id, name, g }], steps,
// dungeon, raid, set, state }]. A reward whose quest you've done is in your bags, so it's left out.
function questUpgrades(c, spec, high) {
  const done = new Set(c.completed || []);
  const inLog = new Set((c.quests || []).map((q) => q.id));
  const byQuest = new Map();
  for (const [sid, it] of Object.entries(state.quests.items || {})) {
    const id = +sid;
    if (it.quests.some((qid) => done.has(qid))) continue;
    const g = itemGain(c, spec, id, high);
    if (!g) continue;
    const qid = it.quests.find((x) => forMe(state.quests.quests[x], c));
    if (qid == null) continue;
    if (!byQuest.has(qid)) byQuest.set(qid, []);
    byQuest.get(qid).push({ id, name: it.name, g });
  }
  const out = [...byQuest.entries()].map(([qid, ups]) => {
    const q = state.quests.quests[qid];
    const steps = questSteps(qid, c, done).filter((s) => s.id !== qid);
    ups.sort((a, b) => a.g.rank - b.g.rank || b.g.gain - a.g.gain);
    return { qid, q, ups, steps, dungeon: state.qDungeon.get(qid), raid: q.raid, set: SET_UPGRADE.has(q.name),
      state: inLog.has(qid) ? "log" : steps.length ? "chain" : (c.level || 1) >= q.req ? "can" : "later" };
  });
  return out.sort((a, b) => a.ups[0].g.rank - b.ups[0].g.rank || b.ups.length - a.ups.length || b.ups[0].g.gain - a.ups[0].g.gain);
}

// hand-in item id -> the set upgrade quests that take it: [{ qid, q, gets: [item ids] }] (your faction and class)
function setUpgradesFor(c) {
  const out = new Map();
  for (const [sid, it] of Object.entries(state.quests.items || {})) {
    const qid = it.quests.find((x) => forMe(state.quests.quests[x], c));
    const q = state.quests.quests[qid];
    if (!q || !SET_UPGRADE.has(q.name)) continue;
    for (const [need] of q.need || []) {
      if (!out.has(need)) out.set(need, new Map());
      const m = out.get(need);
      if (!m.has(qid)) m.set(qid, { qid, q, gets: [] });
      m.get(qid).gets.push(+sid);
    }
  }
  return out;
}

// who gives a quest and where, for your faction: "Name · Zone 79.1, 79.0"
function giverText(q, c) {
  const g = q.givers.find((x) => mine(SIDE[x.side], c)) || q.givers[0];
  if (!g) return "";
  return `${esc(g.name)}${g.zone ? ` · ${esc(g.zone)}${g.x != null ? ` <span class="muted">${g.x.toFixed(1)}, ${g.y.toFixed(1)}</span>` : ""}` : ""}`;
}

const FILT = { "#c-nopvp": "ahb.nopvp", "#c-noworld": "ahb.noworld", "#c-maxg": "ahb.maxg" };
let filtersRestored = false;
function restoreFilters() {
  if (filtersRestored) return;
  filtersRestored = true;
  for (const [id, key] of Object.entries(FILT)) {
    try { const v = localStorage.getItem(key); if (v != null) { if ($(id).type === "checkbox") $(id).checked = v === "1"; else $(id).value = v; } } catch (_) { /* storage is optional */ }
  }
}

async function renderChar(p) {
  restoreFilters();
  const data = await loadChars();
  const chars = data.chars || [];
  if (!chars.length) {
    $("#c-sum").innerHTML = "";
    $("#c-tabs").hidden = true;
    $$("#char .ctab").forEach((el) => { el.hidden = el.dataset.t !== "gear"; });
    $("#c-gear .panel-body").innerHTML = '<p class="empty-note">No characters yet: /reload in game with LetsGetRich, then let the sync publish (or run tools\\ahsnap.py deploy).</p>';
    return;
  }
  $("#c-tabs").hidden = false;
  let saved = null;
  try { saved = localStorage.getItem("ahb.char"); } catch (_) { /* storage is optional */ }
  const c = chars.find((x) => x.guid === p.get("c")) || chars.find((x) => x.guid === saved) || chars[0];
  try { localStorage.setItem("ahb.char", c.guid); } catch (_) { /* storage is optional */ }
  $("#c-pick").innerHTML = chars.map((x) => `<option value="${esc(x.guid)}"${x === c ? " selected" : ""}>${esc(x.name)} · ${x.level} ${esc(x.class?.toLowerCase() || "")}</option>`).join("");

  const specs = Object.keys(data.bis?.[c.class] || {});
  let spec = null;
  try { spec = localStorage.getItem("ahb.spec." + c.guid); } catch (_) { /* storage is optional */ }
  if (!specs.includes(spec)) spec = guessSpec(c);
  $("#c-spec").innerHTML = specs.map((s) => `<option${s === spec ? " selected" : ""}>${esc(s)}</option>`).join("");
  $("#c-spec").hidden = !specs.length;
  const own = myPlan(c, spec, $("#c-high").checked);
  $("#c-tabs a[data-t=mine]").hidden = !own;
  $("#c-mine .panel-body").innerHTML = own ? own.html : '<p class="empty-note">No plan for this class.</p>';
  $("#c-mine .hint").textContent = own ? `${own.have} of ${own.total} pieces` : "";
  const shown = charTab(p.get("t"));
  if (shown === "mine" && !own) charTab("over");
  $("#c-meta").innerHTML = [c.zone, c.money != null ? money(c.money) : "", c.t ? `saved ${ago(c.t)}` : ""].filter(Boolean).join(" · ");

  const high = $("#c-high").checked;
  const { rows, all } = upgrades(c, spec, high);
  const planHref = (d) => "#" + new URLSearchParams({ v: "plan", c: c.guid, ...(d ? { d } : {}) });
  const done = new Set(c.completed || []);
  const inLog = new Map((c.quests || []).map((q) => [q.id, q]));
  const lvl = c.level || 1;

  // enchants: slots with a BiS enchant, and the ones that don't have it yet
  const enchRows = rows.filter((x) => x.worn && state.enchants.bis?.[c.class]?.[spec]?.[x.slot]);
  const enchTodo = enchRows.filter((x) => (x.worn[3] || 0) !== state.enchants.bis[c.class][spec][x.slot]);

  // summary strip
  const stat = (label, html, small) => `<div class="stat"><b>${label}</b><span>${html}</span>${small ? `<small>${small}</small>` : ""}</div>`;
  const nBis = rows.filter((x) => x.rank === 0).length;
  const dq = state.dungeons.flatMap((d) => (d.quests || []).filter((q) => mine(q.faction, c)));
  const plan = specs.length ? farmPlan(c, spec, high) : [];
  $("#c-sum").innerHTML = specs.length ? [
    own ? stat("My plan", `<a href="#${new URLSearchParams({ v: "char", c: c.guid, t: "mine" })}">${own.have} of ${own.total}</a>`, "your own picks") : "",
    stat("Best in slot", `${nBis} of ${rows.length}`, `${spec} · OneForAll pre-raid list`),
    stat("Upgrades", all.size.toLocaleString(), high ? "any level" : `wearable by level ${lvl + SOON}`),
    stat("BiS enchants", `${enchRows.length - enchTodo.length} of ${enchRows.length}`, enchTodo.length ? `${enchTodo.length} to do` : "all done"),
    stat("Best dungeon", plan[0] ? `<a href="${planHref(plan[0].d.name)}">${esc(plan[0].d.name)}</a>` : "—", plan[0] ? `${Math.round(plan[0].any * 100)}% upgrade per run` : ""),
    stat("Dungeon quests", `${dq.filter((q) => done.has(q.id)).length} of ${dq.length}`, "done, your faction"),
  ].join("") : "";

  // overview: biggest upgrades
  const best = specs.length ? biggestUpgrades(c, spec, high, all) : [];
  // pieces you carry that beat what you wear: equip them first
  const equip = rows.filter((x) => x.bag);
  const fromTxt = (x) => !x.worn ? "empty" : x.rank >= 0 ? `#${x.rank + 1}` : "off the list";
  const equipHtml = equip.map((x) => {
    const gain = ((x.rank >= 0 ? x.rank : x.size) - x.bag.rank) / x.size;
    return `<tr><td class="name">${itemA(x.bag.id)}<span class="tag hot">In your ${x.bag.where}</span>
        <span class="sub">${SLOT_LABEL[x.slot]} · ${fromTxt(x)} → ${x.bag.rank === 0 ? "<b class=\"bisw\">BiS</b>" : `#${x.bag.rank + 1}`} · ${x.bag.where === "bank" ? "take it out and equip it" : "equip it"}</span></td>
      <td class="gain-col"><span class="gain" title="${Math.round(gain * 100)}% of the way up the list"><i style="width:${Math.max(4, Math.round(gain * 100))}%"></i></span></td></tr>`;
  }).join("");
  $("#c-best .panel-body").innerHTML = !specs.length
    ? '<p class="empty-note">No BiS lists for this class yet: they come from OneForAll at your next /reload.</p>'
    : best.length || equip.length ? `<table class="rows up-list"><tbody>${equipHtml}${best.slice(0, 12).map((x) => {
      const src = (state.itemSrc.get(x.id) || []).find((s) => mine(s.faction, c));
      const req = itemReq(x.id);
      return `<tr><td class="name">${itemA(x.id)}${req > lvl ? `<span class="rank off">level ${req}</span>` : ""}${srcTag(x.id, c)}
          <span class="sub">${SLOT_LABEL[x.slot]} · ${x.from} → ${x.rank === 0 ? "<b class=\"bisw\">BiS</b>" : `#${x.rank + 1}`}${src?.d ? ` · <a href="${planHref(src.d)}">${esc(whereFrom(x.id, c).find((w) => !w.startsWith("AH")) || src.d)}</a>` : src?.qid ? ` · quest ${whA("quest", src.qid, src.quest)}${src.zone ? ` (${esc(src.zone)})` : ""}` : ""}${state.byKey.get(String(x.id))?.min != null ? ` · AH ${money(state.byKey.get(String(x.id)).min)}` : ""}</span>${srcLine(x.id, c)}</td>
        <td class="gain-col"><span class="gain" title="${Math.round(x.gain * 100)}% of the way up the list"><i style="width:${Math.max(4, Math.round(x.gain * 100))}%"></i></span></td></tr>`;
    }).join("")}</tbody></table>${best.length > 12 ? `<p class="empty-note">${best.length - 12} smaller upgrades on the <a href="#${new URLSearchParams({ v: "char", c: c.guid, t: "gear" })}">Gear</a> tab.</p>` : ""}`
      : '<p class="empty-note">Nothing on the list beats what you wear (for your level).</p>';
  $("#c-best .more").href = "#" + new URLSearchParams({ v: "char", c: c.guid, t: "gear" });

  // overview: quest upgrades, top 10 by BiS rank; where to pick up the quest (or the next step of its chain)
  const qups = specs.length ? questUpgrades(c, spec, high) : [];
  const QTOP = 10;
  $("#c-quests").hidden = !specs.length;
  const wornIds = new Set([...Object.values(c.gear || {}).map((g) => g?.[0]), ...carried(c).keys()]);
  const upTag = (u) => `${itemA(u.id, u.name)} <span class="src">${SLOT_LABEL[u.g.slot]}</span> ${u.g.rank === 0 ? '<span class="rank bis">BiS</span>' : `<span class="rank">#${u.g.rank + 1} of ${u.g.size}</span>`}`;
  $("#c-quests .panel-body").innerHTML = qups.length ? `<table class="rows up-list q-ups"><tbody>${qups.slice(0, QTOP).map((x, i) => {
    const next = x.steps[0];
    const where = next ? next.q : x.q;
    const kind = x.set ? '<span class="tag hot" title="Dungeon Set 1 → Dungeon Set 2: you hand in your set pieces">T0 → T0.5</span>'
      : x.raid ? `<span class="tag hot">Raid: ${esc(x.raid)}</span>` : x.dungeon ? `<a class="tag hot" href="${planHref(x.dungeon)}">Dungeon: ${esc(x.dungeon)}</a>` : "";
    const st = { log: '<span class="rank bis">in your log</span>', can: "", later: `<span class="rank off">level ${x.q.req}</span>`,
      chain: `<span class="rank">chain: ${x.steps.length} step${x.steps.length > 1 ? "s" : ""} first</span>` }[x.state];
    // a set upgrade: the pieces it takes, ✓ the ones you wear or carry, else where they drop
    const hand = x.set && x.q.need ? `<span class="sub">Hand in: ${x.q.need.map(([id, name]) => wornIds.has(id)
      ? `<span class="ok">✓</span> ${itemA(id, name)}` : `${itemA(id, name)}${whereFrom(id, c).length ? ` <span class="muted">(${esc(whereFrom(id, c)[0])})</span>` : ""}`).join(", ")}</span>
      ${x.q.text ? `<span class="sub muted">${esc(x.q.text)}</span>` : ""}` : "";
    return `<tr><td class="star-col"><span class="num-badge">${i + 1}</span></td>
      <td class="name">${x.ups.map(upTag).join('<span class="muted"> + </span>')}
        <span class="sub">${whA("quest", x.qid, x.q.name)} <span class="muted">(${x.q.level})</span> ${st}${kind}</span>
        ${hand}
        ${next ? `<span class="sub">${inLog.has(next.id) ? "Next, in your log:" : "Start with"} ${whA("quest", next.id, next.q?.name || `quest ${next.id}`)}${next.q ? ` <span class="muted">(${next.q.level})</span>` : ""}</span>` : ""}
        ${where && giverText(where, c) ? `<span class="sub">From ${giverText(where, c)}</span>` : ""}</td></tr>`;
  }).join("")}</tbody></table>${qups.length > QTOP ? `<details class="more-ups"><summary>${qups.length - QTOP} more</summary><ul class="ups">${qups.slice(QTOP).map((x) =>
    `<li>${x.ups.map((u) => `${itemA(u.id, u.name)} <span class="src">${SLOT_LABEL[u.g.slot]} · #${u.g.rank + 1}</span>`).join(", ")} ${whA("quest", x.qid, x.q.name)}${x.dungeon ? ` <span class="tag">${esc(x.dungeon)}</span>` : ""}</li>`).join("")}</ul></details>` : ""}`
    : '<p class="empty-note">No quest rewards beat what you wear (for your level).</p>';

  // overview: reputations whose gear beats what you wear
  const reps = specs.length ? repUpgrades(c, spec, high) : [];
  $("#c-rep").hidden = !specs.length;
  $("#c-rep .panel-body").innerHTML = reps.length ? `<table class="rows up-list"><tbody>${reps.map((f) =>
    `<tr><td class="name"><b>${esc(f.faction)}</b> ${f.bg ? '<span class="tag warn" title="Battleground reputation: earned inside that battleground">Battleground</span>' : ""}
      <span class="muted">up to ${esc(STANDINGS[f.need])}</span>
      <span class="sub">${f.items.map((x) => `${itemA(x.id)} <span class="src">${SLOT_LABEL[x.g.slot]} · ${esc(x.standing)}</span> ${x.g.rank === 0 ? '<span class="rank bis">BiS</span>' : `<span class="rank">#${x.g.rank + 1}</span>`}`).join("<br>")}</span></td></tr>`).join("")}</tbody></table>`
    : '<p class="empty-note">No reputation gear on your lists beats what you wear' + ($("#c-nopvp").checked ? " (battleground reputations hidden with PvP)" : "") + ".</p>";

  // overview: farm plan, top 5
  $("#c-plan").hidden = !plan.length;
  $("#c-plan .more").href = planHref();
  $("#c-plan .panel-body").innerHTML = `<table class="rows"><tbody>${plan.slice(0, 5).map((x, i) => {
    const top = x.loot[0] || x.quests[0];
    return `<tr><td class="star-col"><span class="num-badge">${i + 1}</span></td>
      <td class="name"><a href="${planHref(x.d.name)}">${esc(x.d.name)}</a><span class="sub">${x.loot.length} from bosses${x.bis ? ` (${x.bis} BiS)` : ""}${x.quests.length ? ` · ${x.quests.length} from quests` : ""}${top ? ` · best: ${esc(top.name)}` : ""}</span></td>
      <td class="num"><b class="big">${Math.round(x.any * 100)}%</b></td></tr>`;
  }).join("")}</tbody></table>`;

  // overview: enchants to do
  $("#c-ench").hidden = !enchRows.length;
  $("#c-ench .panel-body").innerHTML = enchTodo.length ? `<table class="rows"><tbody>${enchTodo.map((x) =>
    `<tr><td class="slot">${SLOT_LABEL[x.slot]}</td><td class="name">${enchantLine(c, spec, x)}</td></tr>`).join("")}</tbody></table>`
    : '<p class="empty-note ok">✓ Every slot has its BiS enchant.</p>';

  // gear tab; a worn Dungeon Set 1 piece says which quest turns it into Set 2
  const setUps = setUpgradesFor(c);
  const setNote = (id) => !setUps.has(id) ? "" : [...setUps.get(id).values()].map((u) =>
    `<span class="ench">T0.5: ${u.gets.map((g) => itemA(g)).join(", ")} via ${whA("quest", u.qid, u.q.name)}${done.has(u.qid) ? " ✓" : ""}</span>`).join("");
  $("#c-gear .panel-body").innerHTML = !specs.length
    ? '<p class="empty-note">No BiS lists for this class yet: they come from OneForAll at your next /reload.</p>'
    : `<table class="rows gear"><tbody>${rows.map((x) => {
      const upLi = (id) => `<li>${itemA(id)} ${bisList(c, spec, x.slot)[0] === id ? '<span class="rank bis">BiS</span>' : ""}${itemReq(id) > lvl ? `<span class="rank off">level ${itemReq(id)}</span>` : ""}${srcTag(id, c)}<span class="src">${esc(whereFrom(id, c).join(" · "))}</span>${srcLine(id, c)}</li>`;
      const none = !x.ups.length && x.next ? `<span class="muted small">nothing better on the list until level ${x.next}</span>` : "";
      const more = x.ups.slice(3);
      return `<tr><td class="slot">${SLOT_LABEL[x.slot]}</td>
        <td class="name">${x.worn ? itemA(x.worn[0], x.worn[1] || null, x.worn[2]) : '<span class="muted">empty</span>'}${x.worn ? rankTag(x.rank, x.size) : ""}${enchantLine(c, spec, x)}${setNote(x.worn?.[0])}</td>
        <td>${x.bag ? `<span class="ench">In your ${x.bag.where}: ${itemA(x.bag.id)} ${rankTag(x.bag.rank, x.size)} · equip it</span>` : ""}${x.rank === 0 ? '<span class="muted small">best in slot</span>' : x.bag && !x.ups.length ? "" : none || `<ul class="ups">${x.ups.slice(0, 3).map(upLi).join("")}</ul>${more.length ? `<details class="more-ups"><summary>${more.length} more</summary><ul class="ups">${more.map(upLi).join("")}</ul></details>` : ""}`}</td></tr>`;
    }).join("")}</tbody></table>`;

  // dungeons tab: closed unless a quest of it is in your log
  const showAll = $("#c-alld").checked;
  const range = (d) => (d.level || "").match(/\d+/g)?.map(Number) || [0, 99];
  const ds = state.dungeons.filter((d) => { const [lo, hi = lo] = range(d); return showAll || (lo <= lvl + 2 && hi >= lvl - 6); });
  $("#c-dungeons .panel-body").innerHTML = ds.length ? ds.map((d) => {
    const qs = (d.quests || []).filter((q) => mine(q.faction, c));
    const st = (q) => done.has(q.id) ? "done" : inLog.has(q.id) ? "log" : lvl >= (q.requires || 0) ? "can" : "later";
    const nDone = qs.filter((q) => done.has(q.id)).length;
    const nLog = qs.filter((q) => st(q) === "log").length;
    const nCan = qs.filter((q) => st(q) === "can").length;
    const loot = [...new Map((d.bosses || []).flatMap((b) => (b.loot || []).filter((l) => all.has(l[0])).map((l) => [l[0], b.name]))).entries()];
    return `<details class="dng"${nLog ? " open" : ""}><summary><b>${esc(d.name)}</b><span class="pill">${esc(d.level)}</span>
        <span class="counts">${qs.length ? `<span title="quests done">✓ ${nDone}/${qs.length}</span>` : ""}${nLog ? `<span class="log" title="in your log">▶ ${nLog}</span>` : ""}${nCan ? `<span title="can take">○ ${nCan}</span>` : ""}${loot.length ? `<span class="upc" title="upgrades that drop here">↑ ${loot.length}</span>` : ""}</span>
        <a class="map" href="${planHref(d.name)}">Plan ›</a></summary>
      <p class="pill">${esc(d.location || "")}</p>
      ${qs.length ? `<ul class="qs">${qs.map((q) => {
        const s = st(q);
        const ups = (q.rewardItems || []).filter((l) => all.has(l[0]));
        return `<li class="${s}"><span class="st">${{ done: "✓", log: "▶", can: "○", later: "·" }[s]}</span>${whA("quest", q.id, q.name)} <span class="muted">(${q.level}${q.requires ? `, from ${q.requires}` : ""})</span>
          ${s === "later" ? '<span class="muted small">later</span>' : ""}${ups.length ? `<span class="up">↑ ${ups.map((l) => itemA(l[0], l[1], l[2])).join(", ")}</span>` : ""}
          ${(() => { const ch = s !== "done" && chainOf(q, c); return ch && ch.total ? ` <a class="pill" href="${planHref(d.name)}">chain ${ch.done} of ${ch.total}${ch.next ? ` · next: ${esc(ch.next.name)}` : " · ready"}</a>` : ""; })()}
          ${s !== "done" && q.pickup ? `<span class="sub">${esc(q.pickup)}</span>` : ""}</li>`;
      }).join("")}</ul>` : ""}
      ${loot.length ? `<p class="small"><b>Upgrades that drop here:</b> ${loot.map(([id, boss]) => `${itemA(id)} <span class="src">${esc(boss)}</span>`).join(", ")}</p>` : ""}
    </details>`;
  }).join("") : '<p class="empty-note">No dungeons around this level.</p>';

  // quest log, with the dungeon each quest belongs to
  const qDungeon = new Map();
  for (const d of state.dungeons) for (const q of d.quests || []) qDungeon.set(q.id, d.name);
  $("#c-log .panel-body").innerHTML = (c.quests || []).length ? `<ul class="qs dng-log">${c.quests.map((q) =>
    `<li>${q.done ? "✓ " : ""}${q.id ? whA("quest", q.id, q.title) : esc(q.title)} <span class="muted">(${q.level ?? "?"})</span>${qDungeon.has(q.id) ? ` <span class="tag">${esc(qDungeon.get(q.id))}</span>` : ""}</li>`).join("")}</ul>`
    : '<p class="empty-note">The quest log is empty.</p>';
  refreshWowhead();
}

// ---------------------------------------------------------------- browse

function filter() {
  const q = $("#q").value.trim().toLowerCase();
  const type = $("#type").value, sub = $("#subtype").value, slot = $("#slot").value;
  const qual = $("#quality").value === "" ? null : +$("#quality").value;
  const lmin = $("#lmin").value === "" ? null : +$("#lmin").value;
  const lmax = $("#lmax").value === "" ? null : +$("#lmax").value;
  const deals = $("#deals").checked, starred = $("#starred").checked;
  const words = q.split(/\s+/).filter(Boolean);
  let rows = state.rows.filter((r) =>
    (!words.length || words.every((w) => r.lname.includes(w))) &&
    (!type || r.type === type) && (!sub || r.subtype === sub) && (!slot || SLOTS[r.slot] === slot) &&
    (qual == null || (r.quality ?? 1) >= qual) &&
    (lmin == null || (r.req || 0) >= lmin) && (lmax == null || (r.req || 0) <= lmax) &&
    (!deals || r.flip > 0) &&
    (!starred || state.stars.has(r.key)));
  const k = state.sort, d = state.dir;
  rows.sort((a, b) => {
    const x = a[k], y = b[k];
    if (x == null && y == null) return a.lname < b.lname ? -1 : 1;
    if (x == null) return 1;           // blanks last either way
    if (y == null) return -1;
    if (k === "name") return d * (a.lname < b.lname ? -1 : a.lname > b.lname ? 1 : 0);
    return d * (x - y) || (a.lname < b.lname ? -1 : 1);
  });
  state.shown = rows;
}

function renderList() {
  const rows = state.shown, pages = Math.max(1, Math.ceil(rows.length / PAGE));
  state.page = Math.min(state.page, pages - 1);
  const slice = rows.slice(state.page * PAGE, (state.page + 1) * PAGE);
  $("#list tbody").innerHTML = slice.map((r) => `
    <tr tabindex="0" data-key="${esc(r.key)}">
      <td class="star-col">${star(r)}</td>
      <td class="name">${whLink(r, esc(r.name))}<span class="sub">${esc([r.subtype || r.type, SLOTS[r.slot], r.ilvl && `iLvl ${r.ilvl}`].filter(Boolean).join(" · "))}</span></td>
      <td class="num hide-s">${r.req || ""}</td>
      <td class="num">${(r.qty || 0).toLocaleString()}</td>
      <td class="num">${money(r.min)}</td>
      <td class="num hide-s">${money(r.market)}</td>
      <td class="num hide-s">${pct(r.d1)}</td>
      <td class="num hide-s">${pct(r.vs)}</td>
    </tr>`).join("");
  $("#count").textContent = rows.length === state.rows.length
    ? `${rows.length.toLocaleString()} items` : `${rows.length.toLocaleString()} of ${state.rows.length.toLocaleString()} items`;
  $("#page").textContent = `Page ${state.page + 1} of ${pages}`;
  $("#prev").disabled = state.page === 0;
  $("#next").disabled = state.page >= pages - 1;
  $$("#list th").forEach((th) => {
    th.classList.toggle("sorted", th.dataset.sort === state.sort);
    th.classList.toggle("asc", th.dataset.sort === state.sort && state.dir === 1);
  });
  refreshWowhead();
}

// ---------------------------------------------------------------- one item

async function loadHistory(key) {
  const shard = String(+itemId(key) % state.data.shards).padStart(2, "0");
  if (!state.history[shard]) state.history[shard] = await getJSON(`data/${state.realm.slug}/history/${shard}.json`).catch(() => ({}));
  return state.history[shard][key] || [];
}

function setStarButton(r) {
  const on = state.stars.has(r.key);
  $("#i-star").setAttribute("aria-pressed", on);
  $("#i-star").textContent = on ? "★ Wanted" : "☆ Want";
}

async function showItem(key) {
  const r = state.byKey.get(key);
  if (!r) { location.hash = "#v=home"; return; }
  show("item");
  window.scrollTo(0, 0);
  $("#i-star").dataset.key = key;
  setStarButton(r);
  $("#i-name").innerHTML = whLink(r, esc(r.name));
  $("#i-meta").textContent = [r.type, r.subtype, SLOTS[r.slot], r.ilvl && `Item level ${r.ilvl}`, r.req && `Requires level ${r.req}`]
    .filter(Boolean).join(" · ");
  const stat = (label, html, small) => `<div class="stat"><b>${label}</b><span>${html}</span>${small ? `<small>${small}</small>` : ""}</div>`;
  $("#i-stats").innerHTML = [
    stat("Lowest buyout", money(r.min), "each"),
    stat("Market price", money(r.market), "each, what most sell at"),
    stat(`Usual (${state.data.usualDays || 14} days)`, r.usual ? money(r.usual) : '<span class="muted">–</span>',
      r.usual ? `now ${pct(r.vs)}` : "needs more scans"),
    stat(state.dayLabel ? `Since ${state.dayLabel}` : "Change", pct(r.d1), r.day ? `was ${moneyText(r.day)}` : "not in that scan"),
    state.weekLabel ? stat(`Since ${state.weekLabel}`, pct(r.w1), r.week ? `was ${moneyText(r.week)}` : "not in that scan") : "",
    stat("Available", (r.qty || 0).toLocaleString(), `in ${r.auctions} auction${r.auctions === 1 ? "" : "s"}${r.qday != null ? ` · ${r.qday.toLocaleString()} on ${state.dayLabel}` : ""}`),
    stat("Vendor pays", money(r.vendor || null)),
  ].join("");

  const callouts = [];
  if (r.plan) {
    const p = r.plan;
    callouts.push(`<div class="callout"><h3>Flip</h3><p>Buy ${p.n > 1 ? `the ${p.n} cheapest (${money(p.cost)} in all)` : `the lowest at ${money(p.cost)}`}, relist at ${money(p.price)}:
    <b class="pos">${money(p.profit)}</b> profit after the 5% cut (${Math.round((p.profit / p.cost) * 100)}%). ${p.blind ? "It's the only one listed, so yours" : "Yours"} would be the cheapest; at about ${r.sold} sold in 2 weeks
    (half counted, since expired auctions look like sales) it should sell in ${daysText(p.days)}.${r.seen < 8 ? " Few scans so far: check the chart before buying." : ""}</p></div>`);
  }
  if (r.vflip) callouts.push(`<div class="callout"><h3>Vendor flip</h3><p>Listed at ${money(r.min)}, a vendor pays ${money(r.vendor)}: <b class="pos">${money(r.vflip)}</b> each, no waiting.</p></div>`);
  $("#i-flip").innerHTML = callouts.join("");
  await loadGrind();
  const fi = state.farm.items?.[r.name];
  const gz = grindZonesFor(String(itemId(r.key)));
  const itemMap = `https://www.wowhead.com/${WOWHEAD}/item=${itemId(r.key)}`;
  $("#i-farm").innerHTML = fi ? `<div class="callout"><h3>Where to get it · ${esc(HOW[fi.how])}
      ${mapLink(itemMap, "What drops or gathers it, with maps ›")}</h3>
    ${(fi.spots || []).length ? `<ul class="spots">${fi.spots.map(([z, where]) => `<li><b>${esc(z)}</b>: ${esc(where)} ${mapLink(zoneMap(z), "map ›")}</li>`).join("")}</ul>` : ""}
    <p>${fi.zones.map((z) => { const lv = state.farm.zones[z]; const href = zoneMap(z);
      return `${href ? `<a href="${href}" target="_blank" rel="noopener">${esc(z)}</a>` : esc(z)}${lv ? ` <span class="muted">(${lv[0]}–${lv[1]})</span>` : ""}`; }).join(", ")}</p>
    ${gz.length ? `<p><b>Farm maps:</b> ${gz.slice(0, 12).map((x) => `<a href="${mapHref(x.id, String(itemId(r.key)))}">${esc(x.name)}</a> <span class="muted">(${x.mobs ? `${x.mobs} mob${x.mobs === 1 ? "" : "s"}` : `${x.nodes} nodes`})</span>`).join(", ")}${gz.length > 12 ? ` + ${gz.length - 12} more` : ""}</p>` : ""}
    ${fi.note ? `<p class="muted">${esc(fi.note)}</p>` : ""}</div>` : "";

  if (!r.listings.length) {
    $("#i-listings").innerHTML = '<tbody><tr><td class="muted">No price breakdown in this scan: see lowest and market above.</td></tr></tbody>';
  } else if (r.listings[0].length === 2) {
    // [unit price, quantity] steps of Crafter's Journal's price ladder
    let run = 0;
    const SHOWN = 15;
    $("#i-listings").innerHTML = `<thead><tr><th class="num">Each</th><th class="num">Available</th><th class="num hide-s">Cost to buy up to here</th></tr></thead><tbody>` +
      r.listings.map(([each, q], i) => { run += each * q; return `<tr${i >= SHOWN ? ' class="extra" hidden' : ""}><td class="num">${money(each)}</td><td class="num">${q.toLocaleString()}</td><td class="num hide-s">${money(run)}</td></tr>`; }).join("") +
      (r.listings.length > SHOWN ? `<tr class="more-row"><td colspan="3"><button type="button" class="link" id="i-more">Show all ${r.listings.length} price steps</button></td></tr>` : "") + "</tbody>";
    $("#i-more")?.addEventListener("click", () => { $$("#i-listings tr.extra").forEach((tr) => { tr.hidden = false; }); $("#i-more").closest("tr").remove(); });
  } else $("#i-listings").innerHTML = `<thead><tr><th class="num">Stack</th><th class="num">Each</th><th class="num">Buyout</th>
    <th class="num hide-s">Bid</th><th class="hide-s">Time left</th><th class="num">Auctions</th></tr></thead><tbody>` +
    r.listings.map(([buy, bid, stack, tl, n]) => `<tr><td class="num">${stack}</td>
      <td class="num">${buy ? money(buy / stack) : '<span class="muted">bid only</span>'}</td>
      <td class="num">${buy ? money(buy) : ""}</td><td class="num hide-s">${money(bid || null)}</td>
      <td class="hide-s">${TIME_LEFT[tl] || "?"}</td><td class="num">${n}</td></tr>`).join("") + "</tbody>";
  refreshWowhead();
  $("#i-chart").innerHTML = '<p class="muted">Loading…</p>';
  $("#i-qty").innerHTML = "";
  const h = await loadHistory(key);
  if (new URLSearchParams(location.hash.slice(1)).get("item") !== key) return;   // moved on meanwhile
  state.itemHistory = h;
  drawCharts();
  $("#i-hist-table table").innerHTML = `<thead><tr><th>Scan</th><th class="num">Lowest</th><th class="num">Market</th><th class="num">Available</th></tr></thead><tbody>` +
    h.slice().reverse().map(([t, lo, mkt, q]) => `<tr><td>${stamp(t)}</td><td class="num">${money(lo)}</td><td class="num">${money(mkt)}</td><td class="num">${q.toLocaleString()}</td></tr>`).join("") + "</tbody>";
}

function drawCharts() {
  const h = state.itemHistory || [];
  $$("#i-range button").forEach((b) => b.classList.toggle("on", +b.dataset.days === state.range));
  const since = state.range ? state.data.t - state.range * 86400 : 0;
  const pts = h.filter((p) => p[0] >= since);
  chart($("#i-chart"), pts);
  qtyChart($("#i-qty"), pts);
}

const SVGNS = "http://www.w3.org/2000/svg";
function svgAdder(svg) {
  return (tag, attrs, text) => {
    const e = document.createElementNS(SVGNS, tag);
    for (const k in attrs) e.setAttribute(k, attrs[k]);
    if (text != null) e.textContent = text;
    svg.appendChild(e);
    return e;
  };
}

// two lines on one money axis: market (series 1) and lowest (series 2); crosshair + tooltip on hover
function chart(el, h) {
  const pts = h.filter((p) => p[1] != null || p[2] != null);
  if (pts.length < 2) {
    el.innerHTML = `<p class="muted">${pts.length ? "One scan in this range. The chart fills in as you scan more." : "No buyout prices recorded in this range."}</p>`;
    return;
  }
  const series = [
    { name: "Market", i: 2, color: "var(--series-1)" },
    { name: "Lowest", i: 1, color: "var(--series-2)" },
  ];
  el.innerHTML = `<div class="legend">${series.map((s) => `<span style="--c:${s.color}">${s.name}</span>`).join("")}</div><svg role="img" aria-label="Price history: market and lowest buyout"></svg>`;
  const svg = el.querySelector("svg");
  const W = svg.clientWidth || 600, H = 260, m = { l: 56, r: 56, t: 8, b: 24 };
  svg.setAttribute("viewBox", `0 0 ${W} ${H}`);
  const t0 = pts[0][0], t1 = pts[pts.length - 1][0];
  const top = Math.max(...pts.flatMap((p) => [p[1] || 0, p[2] || 0])) * 1.1 || 1;
  const step = niceStep(top / 4), ymax = Math.ceil(top / step) * step;
  const x = (t) => m.l + (t1 === t0 ? 0.5 : (t - t0) / (t1 - t0)) * (W - m.l - m.r);
  const y = (v) => H - m.b - (v / ymax) * (H - m.t - m.b);
  const add = svgAdder(svg);
  for (let v = 0; v <= ymax + 1e-9; v += step) {
    add("line", { x1: m.l, x2: W - m.r, y1: y(v), y2: y(v), stroke: "var(--grid)", "stroke-width": 1 });
    add("text", { x: m.l - 8, y: y(v) + 4, "text-anchor": "end", "font-size": 11, fill: "var(--ink-3)" }, moneyText(v));
  }
  const ticks = Math.min(5, pts.length);
  for (let i = 0; i < ticks; i++) {
    const t = t0 + ((t1 - t0) * i) / Math.max(1, ticks - 1);
    add("text", { x: x(t), y: H - 6, "text-anchor": i === 0 ? "start" : i === ticks - 1 ? "end" : "middle", "font-size": 11, fill: "var(--ink-3)" }, day(t));
  }
  const ends = [];
  for (const s of series) {
    const p = pts.filter((q) => q[s.i] != null);
    if (!p.length) continue;
    add("path", { d: p.map((q, j) => `${j ? "L" : "M"}${x(q[0]).toFixed(1)},${y(q[s.i]).toFixed(1)}`).join(""),
      fill: "none", stroke: s.color, "stroke-width": 2, "stroke-linejoin": "round", "stroke-linecap": "round" });
    if (p.length <= 20) for (const q of p) add("circle", { cx: x(q[0]), cy: y(q[s.i]), r: 4, fill: s.color, stroke: "var(--surface)", "stroke-width": 2 });
    const last = p[p.length - 1];
    ends.push({ s, y: y(last[s.i]) });
  }
  // direct labels at the right end, nudged apart when the lines finish close together
  ends.sort((a, b) => a.y - b.y);
  for (let i = 1; i < ends.length; i++) if (ends[i].y - ends[i - 1].y < 14) ends[i].y = ends[i - 1].y + 14;
  for (const e of ends) add("text", { x: W - m.r + 6, y: e.y + 4, "font-size": 12, fill: "var(--ink-2)" }, e.s.name);

  const cross = add("line", { y1: m.t, y2: H - m.b, stroke: "var(--ink-3)", "stroke-width": 1, visibility: "hidden" });
  const dots = series.map((s) => add("circle", { r: 5, fill: s.color, stroke: "var(--surface)", "stroke-width": 2, visibility: "hidden" }));
  const hit = add("rect", { x: m.l, y: 0, width: W - m.l - m.r, height: H, fill: "transparent" });
  const tip = document.createElement("div");
  tip.className = "tip";
  tip.hidden = true;
  el.appendChild(tip);
  const move = (ev) => {
    const box = svg.getBoundingClientRect();
    const px = ((ev.clientX - box.left) / box.width) * W;
    let best = pts[0];
    for (const p of pts) if (Math.abs(x(p[0]) - px) < Math.abs(x(best[0]) - px)) best = p;
    const bx = x(best[0]);
    cross.setAttribute("x1", bx); cross.setAttribute("x2", bx); cross.setAttribute("visibility", "visible");
    series.forEach((s, j) => {
      const v = best[s.i];
      dots[j].setAttribute("visibility", v == null ? "hidden" : "visible");
      if (v != null) { dots[j].setAttribute("cx", bx); dots[j].setAttribute("cy", y(v)); }
    });
    tip.innerHTML = `<div class="k">${stamp(best[0])}</div>` +
      series.map((s) => `<div><span class="sw" style="background:${s.color}"></span>${s.name}: ${money(best[s.i])}</div>`).join("") +
      `<div class="k">${best[3].toLocaleString()} available</div>`;
    tip.hidden = false;
    const left = (bx / W) * box.width + 24;
    tip.style.left = Math.max(0, Math.min(left, el.clientWidth - tip.offsetWidth - 8)) + "px";
    tip.style.top = "40px";
  };
  hit.addEventListener("pointermove", move);
  hit.addEventListener("pointerdown", move);
  hit.addEventListener("pointerleave", () => {
    tip.hidden = true;
    cross.setAttribute("visibility", "hidden");
    dots.forEach((d) => d.setAttribute("visibility", "hidden"));
  });
}

// quantity available at each scan: its own small chart under the prices (never a second axis on the price chart)
function qtyChart(el, pts) {
  if (pts.length < 2) { el.innerHTML = ""; return; }
  el.innerHTML = '<p class="cap">Available at each scan</p><svg role="img" aria-label="Quantity available at each scan"></svg>';
  const svg = el.querySelector("svg");
  const W = svg.clientWidth || 600, H = 90, m = { l: 56, r: 56, t: 4, b: 4 };
  svg.setAttribute("viewBox", `0 0 ${W} ${H}`);
  const add = svgAdder(svg);
  const t0 = pts[0][0], t1 = pts[pts.length - 1][0];
  const qmax = Math.max(...pts.map((p) => p[3] || 0)) || 1;
  const x = (t) => m.l + (t1 === t0 ? 0.5 : (t - t0) / (t1 - t0)) * (W - m.l - m.r);
  const bw = Math.max(3, Math.min(14, (W - m.l - m.r) / pts.length - 2));
  add("text", { x: m.l - 8, y: m.t + 10, "text-anchor": "end", "font-size": 11, fill: "var(--ink-3)" }, qmax.toLocaleString());
  add("line", { x1: m.l, x2: W - m.r, y1: H - m.b, y2: H - m.b, stroke: "var(--grid)", "stroke-width": 1 });
  const tip = document.createElement("div");
  tip.className = "tip";
  tip.hidden = true;
  el.appendChild(tip);
  for (const p of pts) {
    const hgt = Math.max(1, ((p[3] || 0) / qmax) * (H - m.t - m.b));
    const bx = x(p[0]) - bw / 2;
    // rounded top, square at the baseline
    const r = Math.min(4, bw / 2, hgt);
    const yTop = H - m.b - hgt;
    add("path", { d: `M${bx},${H - m.b}V${yTop + r}Q${bx},${yTop} ${bx + r},${yTop}H${bx + bw - r}Q${bx + bw},${yTop} ${bx + bw},${yTop + r}V${H - m.b}Z`, fill: "var(--qty)" });
    const hit = add("rect", { x: bx - 3, y: 0, width: bw + 6, height: H, fill: "transparent" });
    hit.addEventListener("pointerenter", () => {
      tip.innerHTML = `<div class="k">${stamp(p[0])}</div><div>${(p[3] || 0).toLocaleString()} available</div>`;
      tip.hidden = false;
      const box = svg.getBoundingClientRect();
      tip.style.left = Math.max(0, Math.min((x(p[0]) / W) * box.width + 16, el.clientWidth - tip.offsetWidth - 8)) + "px";
      tip.style.top = "0px";
    });
    hit.addEventListener("pointerleave", () => { tip.hidden = true; });
  }
}

function niceStep(raw) {
  const p = Math.pow(10, Math.floor(Math.log10(raw || 1)));
  const f = raw / p;
  return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10) * p;
}

// ---------------------------------------------------------------- quick search in the header

let sugg = [], suggAt = -1;
function suggest() {
  const q = $("#gq").value.trim().toLowerCase();
  if (q.length < 2) { $("#suggest").hidden = true; sugg = []; return; }
  const words = q.split(/\s+/);
  const hits = state.rows.filter((r) => words.every((w) => r.lname.includes(w)));
  hits.sort((a, b) => (b.lname.startsWith(q) - a.lname.startsWith(q)) || (b.qty || 0) - (a.qty || 0));
  sugg = hits.slice(0, 8);
  suggAt = -1;
  $("#suggest").innerHTML = sugg.map((r, i) => `<li role="option" data-i="${i}"><span class="rq${r.quality ?? 1}">${esc(r.name)}</span><span>${money(r.min)}</span></li>`).join("")
    + (hits.length > 8 ? `<li role="option" data-i="all" class="muted">All ${hits.length.toLocaleString()} matches ›</li>` : "");
  $("#suggest").hidden = !sugg.length;
}
function pickSuggestion(i) {
  const q = $("#gq").value.trim();
  $("#suggest").hidden = true;
  if (i === "all" || i < 0 || !sugg[i]) {
    location.hash = "#" + new URLSearchParams({ v: "browse", r: state.realm.slug, q, sort: "-qty" });
  } else {
    location.hash = "#" + new URLSearchParams({ r: state.realm.slug, item: sugg[i].key });
  }
  $("#gq").value = "";
  $("#gq").blur();
}

// ---------------------------------------------------------------- the address bar holds the view

const FIELDS = ["q", "type", "subtype", "slot", "quality", "lmin", "lmax"];

function browseHash() {
  const p = new URLSearchParams();
  p.set("v", "browse");
  p.set("r", state.realm?.slug || "");
  for (const f of FIELDS) if ($("#" + f).value) p.set(f, $("#" + f).value);
  if ($("#deals").checked) p.set("deals", "1");
  if ($("#starred").checked) p.set("starred", "1");
  if (state.sort !== "name" || state.dir !== 1) p.set("sort", (state.dir < 0 ? "-" : "") + state.sort);
  if (state.page) p.set("p", state.page + 1);
  return "#" + p.toString();
}

function update(resetPage = true) {
  if (resetPage) state.page = 0;
  filter();
  renderList();
  history.replaceState(null, "", browseHash());
}

function show(view) {
  state.view = view;
  for (const v of ["home", "browse", "buffs", "farm", "map", "char", "plan", "item"]) $("#" + v).hidden = v !== view;
  $$(".tabs a").forEach((a) => a.classList.toggle("on", a.dataset.v === ({ map: "farm", plan: "char" }[view] || view)));
}

// browse filters from the address bar
function readBrowse(p) {
  for (const f of FIELDS) $("#" + f).value = p.get(f) ?? "";
  fillSubtypes();
  if (p.get("subtype")) $("#subtype").value = p.get("subtype");
  $("#deals").checked = p.get("deals") === "1";
  $("#starred").checked = p.get("starred") === "1";
  const s = p.get("sort");
  state.dir = s?.startsWith("-") ? -1 : 1;
  state.sort = s ? s.replace(/^-/, "") : "name";
  filter();
  state.page = Math.max(0, (+p.get("p") || 1) - 1);
  renderList();
}

async function route() {
  const p = new URLSearchParams(location.hash.slice(1));
  const slug = p.get("r");
  if (slug && slug !== state.realm?.slug) await loadRealm(slug);
  const item = p.get("item");
  if (item) return showItem(item);
  const v = p.get("v") || "home";
  if (v === "browse") { show("browse"); readBrowse(p); }
  else if (v === "farm") { show("farm"); await loadGrind(); renderFarm(); }
  else if (v === "map") { show("map"); window.scrollTo(0, 0); await renderMap(p); }
  else if (v === "char") { show("char"); await renderChar(p); }
  else if (v === "plan") { show("plan"); window.scrollTo(0, 0); await renderPlan(p); }
  else if (v === "buffs") { show("buffs"); renderBuffs(); }
  else { show("home"); renderHome(); }
}

// ---------------------------------------------------------------- start

async function start() {
  loadStars();
  try {
    state.realms = await getJSON("data/realms.json");
  } catch (_) {
    state.realms = [];
  }
  if (!state.realms.length) {
    $("#empty").hidden = false;
    $("#empty").textContent = "No scans published yet. Scan in game with Crafter's Journal, /reload, and the sync publishes it.";
    return;
  }
  state.farm = await getJSON("farming.json").catch(() => ({ zones: {}, items: {} }));
  state.buffs = await getJSON("buffs.json").catch(() => ({ kits: {} }));
  state.dmf = await getJSON("darkmoon.json").catch(() => ({ turnins: [] }));
  state.de = await getJSON("disenchant.json").catch(() => ({}));
  loadKitEdits();
  $("#realm").innerHTML = state.realms.map((r) => `<option value="${esc(r.slug)}">${esc(r.label)}</option>`).join("");
  if (state.realms.length < 2) $("#realm").hidden = true;

  const p = new URLSearchParams(location.hash.slice(1));
  let saved = null;
  try { saved = localStorage.getItem("ahb.realm"); } catch (_) { /* storage is optional */ }
  try { state.range = +(localStorage.getItem("ahb.range") ?? 14); } catch (_) { /* storage is optional */ }
  await loadRealm(p.get("r") || saved || state.realms[0].slug);
  await route();

  // A tab left open keeps the data it loaded: look for a newer scan when the tab comes back and every 2 minutes.
  let checking = false;
  const checkNewScan = async () => {
    if (checking || document.hidden) return;
    checking = true;
    try {
      const realms = await getJSON("data/realms.json");
      const now = realms.find((r) => r.slug === state.realm.slug);
      if (now && now.t > state.realm.t) {
        state.realms = realms;
        if (state.chars) { state.chars = null; await loadChars(); } // characters are saved by the same /reload
        await loadRealm(now.slug);
        await route();
      }
    } catch (_) { /* offline or signed out: try again later */ }
    checking = false;
  };
  document.addEventListener("visibilitychange", checkNewScan);
  setInterval(checkNewScan, 120000);

  // browse controls
  let typing;
  $("#q").addEventListener("input", () => { clearTimeout(typing); typing = setTimeout(update, 150); });
  $("#type").addEventListener("change", () => { fillSubtypes(); update(); });
  for (const id of ["#subtype", "#slot", "#quality", "#deals", "#starred"]) $(id).addEventListener("change", () => update());
  for (const id of ["#lmin", "#lmax"]) $(id).addEventListener("input", () => update());
  $("#realm").addEventListener("change", async (e) => { await loadRealm(e.target.value); await route(); });
  $$("#list th[data-sort]").forEach((th) => th.addEventListener("click", () => {
    const k = th.dataset.sort;
    if (state.sort === k) state.dir = -state.dir;
    else { state.sort = k; state.dir = k === "name" ? 1 : ["qty", "req", "d1"].includes(k) ? -1 : 1; }
    update();
  }));
  $("#prev").addEventListener("click", () => { state.page--; update(false); window.scrollTo(0, 0); });
  $("#next").addEventListener("click", () => { state.page++; update(false); window.scrollTo(0, 0); });

  // farm controls
  $("#f-how").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-how]");
    if (b) { state.how = b.dataset.how; renderFarm(); }
  });
  try { $("#f-lvl").value = localStorage.getItem("ahb.level") || ""; } catch (_) { /* storage is optional */ }
  $("#f-lvl").addEventListener("input", () => {
    try { localStorage.setItem("ahb.level", $("#f-lvl").value); } catch (_) { /* storage is optional */ }
    renderFarm();
  });

  // item page
  $("#back").addEventListener("click", () => { if (history.length > 1) history.back(); else location.hash = "#v=home"; });
  $("#i-range").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-days]");
    if (!b) return;
    state.range = +b.dataset.days;
    try { localStorage.setItem("ahb.range", state.range); } catch (_) { /* storage is optional */ }
    drawCharts();
  });
  $("#i-star").addEventListener("click", () => {
    const k = $("#i-star").dataset.key;
    if (state.stars.has(k)) state.stars.delete(k); else state.stars.add(k);
    saveStars();
    setStarButton(state.byKey.get(k));
  });

  // buffs: remove (×), add (the box under each list), back to defaults
  $("#kits").addEventListener("submit", (ev) => {
    ev.preventDefault();
    const form = ev.target.closest("form[data-kit]");
    const name = form.querySelector("input").value.trim();
    const real = [...state.byName.keys()].find((n) => n.toLowerCase() === name.toLowerCase());
    if (!name) return;
    if (!real && !confirm(`"${name}" isn't on the auction house right now. Add it anyway?`)) return;
    editKit(form.dataset.kit, real || name, true);
    renderBuffs();
  });
  $("#kits").addEventListener("click", (ev) => {
    const rm = ev.target.closest("button[data-kit-rm]");
    const reset = ev.target.closest("button[data-kit-reset]");
    if (rm) { ev.stopPropagation(); editKit(rm.dataset.kit, rm.dataset.kitRm, false); renderBuffs(); }
    if (reset) { delete state.kitEdits[reset.dataset.kitReset]; saveKitEdits(); renderBuffs(); }
  }, true);

  // characters: pick one, pick the spec for the BiS list, all dungeon levels
  const charHash = (guid) => "#" + new URLSearchParams({ v: "char", c: guid });
  $("#c-pick").addEventListener("change", (e) => { location.hash = charHash(e.target.value); });
  $("#c-spec").addEventListener("change", (e) => {
    try { localStorage.setItem("ahb.spec." + $("#c-pick").value, e.target.value); } catch (_) { /* storage is optional */ }
    renderChar(new URLSearchParams(location.hash.slice(1)));
  });
  $("#char").addEventListener("click", (ev) => {
    const a = ev.target.closest("#c-tabs a[data-t], #c-best .more[data-t]");
    if (!a) return;
    ev.preventDefault();
    const p = new URLSearchParams(location.hash.slice(1));
    p.set("t", charTab(a.dataset.t));
    history.replaceState(null, "", "#" + p);
  });
  // the upgrade filters are remembered in this browser (restored in restoreFilters, before the first render)
  for (const [id, key] of Object.entries(FILT)) {
    $(id).addEventListener("change", () => { try { localStorage.setItem(key, $(id).type === "checkbox" ? ($(id).checked ? "1" : "0") : $(id).value); } catch (_) { /* storage is optional */ } });
  }
  for (const id of ["#c-alld", "#c-high", ...Object.keys(FILT)]) $(id).addEventListener("change", () => renderChar(new URLSearchParams(location.hash.slice(1))));
  loadChars().then((d) => { $('.tabs a[data-v="char"]').hidden = !(d.chars || []).length; });

  // farm map: one material or all, highlight a mob's circles from its row, back
  $("#m-items").addEventListener("click", (ev) => {
    const b = ev.target.closest("button[data-i]");
    if (!b) return;
    const p = new URLSearchParams(location.hash.slice(1));
    if (b.dataset.i) p.set("i", b.dataset.i); else p.delete("i");
    history.replaceState(null, "", "#" + p);
    renderMap(p);
  });
  const hl = (nid) => {
    $$("#m-svg .spot").forEach((g) => { g.classList.toggle("hl", g.dataset.m === nid); g.classList.toggle("dim", !!nid && g.dataset.m !== nid); });
    $$("#m-mobs tr[data-m]").forEach((tr) => tr.classList.toggle("hl", tr.dataset.m === nid));
  };
  $("#m-mobs").addEventListener("mouseover", (ev) => hl(ev.target.closest("tr[data-m]")?.dataset.m || null));
  $("#m-mobs").addEventListener("mouseleave", () => hl(null));
  $("#m-svg").addEventListener("mouseover", (ev) => hl(ev.target.closest(".spot")?.dataset.m || null));
  $("#m-svg").addEventListener("mouseleave", () => hl(null));
  $("#p-back").addEventListener("click", () => { if (history.length > 1) history.back(); else location.hash = "#v=char"; });
  $("#m-back").addEventListener("click", () => { if (history.length > 1) history.back(); else location.hash = "#v=farm"; });

  // home buttons that scroll to a panel on the page
  $(".quick").addEventListener("click", (ev) => {
    const b = ev.target.closest("[data-jump]");
    if (b) $("#" + b.dataset.jump).scrollIntoView({ behavior: "smooth", block: "start" });
  });

  // anywhere: stars toggle, rows open their item (links inside rows open here, not on Wowhead)
  document.addEventListener("click", (ev) => {
    const s = ev.target.closest("button[data-star]");
    if (s) {
      ev.preventDefault();
      ev.stopPropagation();
      const k = s.dataset.star;
      if (state.stars.has(k)) state.stars.delete(k); else state.stars.add(k);
      saveStars();
      const on = state.stars.has(k);
      $$(`button[data-star="${CSS.escape(k)}"]`).forEach((b) => { b.classList.toggle("on", on); b.textContent = on ? "★" : "☆"; b.setAttribute("aria-pressed", on); });
      if (state.view === "home") renderHome();
      return;
    }
    const tr = ev.target.closest("tr[data-key]");
    if (!tr) return;
    ev.preventDefault();
    location.hash = "#" + new URLSearchParams({ r: state.realm.slug, item: tr.dataset.key });
  });
  $("#list tbody").addEventListener("keydown", (ev) => {
    const tr = ev.target.closest("tr[data-key]");
    if (ev.key === "Enter" && tr) location.hash = "#" + new URLSearchParams({ r: state.realm.slug, item: tr.dataset.key });
  });

  // quick search: type, arrows, Enter; "/" jumps to it
  $("#gq").addEventListener("input", suggest);
  $("#gq").addEventListener("keydown", (ev) => {
    const n = $$("#suggest li").length;
    if (ev.key === "ArrowDown" || ev.key === "ArrowUp") {
      ev.preventDefault();
      if (!n) return;
      suggAt = (suggAt + (ev.key === "ArrowDown" ? 1 : -1) + n) % n;
      $$("#suggest li").forEach((li, i) => li.classList.toggle("on", i === suggAt));
    } else if (ev.key === "Enter") {
      ev.preventDefault();
      const li = $$("#suggest li")[suggAt];
      pickSuggestion(li ? (li.dataset.i === "all" ? "all" : +li.dataset.i) : (sugg.length === 1 ? 0 : "all"));
    } else if (ev.key === "Escape") {
      $("#suggest").hidden = true;
      $("#gq").blur();
    }
  });
  $("#suggest").addEventListener("mousedown", (ev) => {
    const li = ev.target.closest("li");
    if (li) { ev.preventDefault(); pickSuggestion(li.dataset.i === "all" ? "all" : +li.dataset.i); }
  });
  $("#gq").addEventListener("blur", () => setTimeout(() => { $("#suggest").hidden = true; }, 100));
  document.addEventListener("keydown", (ev) => {
    if (ev.key === "/" && !/INPUT|SELECT|TEXTAREA/.test(document.activeElement?.tagName)) { ev.preventDefault(); $("#gq").focus(); }
  });

  window.addEventListener("hashchange", route);
}

start();
