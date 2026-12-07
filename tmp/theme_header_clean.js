<script>
  (function() {
    console.log("WisBees Official Dashboard Initializing (Live Scraped BSE / Groww / AMFI / SEBI Feeds)...");

  // --------------------------------------------------------------------------
  // APPLICATION STATE & LIVE DATASET LOADER
  // --------------------------------------------------------------------------
  const appState = {
    loading: true,
  loadError: null,
  activeTab: 'overview',
  activeSegment: 'all',
  nfoFilter: 'all',
  sebiFilter: 'all',
  closedLimit: 25,
  listedLimit: 25,
  searchQuery: '',
  activeDossierSlug: null,
  activeNfoSlug: null,
  activePdfModal: null,
  activeFinTab: null,
  activeSrTab: 'strengths',
  data: null,
  forumTopicsByUrl: { },
  reminders: [],
  currentUser: null,
  authChecked: false,
  loginPromptItem: null,
  toast: null
  };

  function getCsrfToken() {
    const meta = document.querySelector('meta[name="csrf-token"]');
  return meta ? meta.getAttribute('content') : '';
  }

  async function ensureCsrfToken() {
    let token = getCsrfToken();
  if (token) return token;
  try {
      const r = await fetch('/session/csrf.json', {
    credentials: 'same-origin',
  headers: {'Accept': 'application/json' }
      });
  if (r.ok) {
        const d = await r.json();
  return d.csrf || '';
      }
    } catch (e) { }
  return '';
  }

  async function refreshUserAndReminders(rerender) {
    try {
      const res = await fetch('/session/current.json', {
    credentials: 'same-origin',
  headers: {'Accept': 'application/json' }
      });
  if (res.ok) {
        const d = await res.json();
  appState.currentUser = (d && d.current_user) ? d.current_user : null;
      } else {
    appState.currentUser = null;
      }
    } catch (e) {
    appState.currentUser = null;
    }
  appState.authChecked = true;

  if (appState.currentUser) {
      try {
        const rRes = await fetch('/wisbees/reminders', {
    credentials: 'same-origin',
  headers: {'Accept': 'application/json' }
        });
  if (rRes.ok) {
          const rd = await rRes.json();
  if (Array.isArray(rd.reminders)) {
    appState.reminders = rd.reminders;
          }
  if (rd.user && rd.user.email && !appState.currentUser.email) {
    appState.currentUser.email = rd.user.email;
          }
        }
      } catch (e) { }
    } else {
    appState.reminders = [];
    }

  if (rerender) rerenderCurrentView();
  }

  let toastTimer = null;
  function showToast(message, type) {
    appState.toast = { message: message, type: type || 'success' };
  syncToastDom();
  if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
    appState.toast = null;
  syncToastDom();
    }, 5200);
  }

  function syncToastDom() {
    const existing = document.getElementById('wb-toast-banner');
  if (existing) existing.remove();
  if (!appState.toast) return;
  const el = document.createElement('div');
  el.id = 'wb-toast-banner';
  el.className = `wb-toast-banner ${appState.toast.type === 'error' ? 'wb-toast-error' : 'wb-toast-success'}`;
  el.innerHTML = `
  <span class="wb-toast-text">${esc(appState.toast.message)}</span>
  <button type="button" class="wb-toast-close" aria-label="Dismiss">&times;</button>
  `;
    el.querySelector('.wb-toast-close').onclick = () => {
    appState.toast = null;
  syncToastDom();
    };
  document.body.appendChild(el);
  }

  function triggerDiscourseLogin(isSignup) {
    appState.loginPromptItem = null;
  syncLoginModalDom();
  const sel = isSignup
  ? '.d-header .sign-up-button, header .sign-up-button, .header-buttons .sign-up-button'
  : '.d-header .login-button, header .login-button, .header-buttons .login-button';
  const btn = document.querySelector(sel);
  if (btn) {
    btn.click();
    } else {
    window.location.href = isSignup ? '/signup' : '/login';
    }
  }

  function syncLoginModalDom() {
    const existing = document.getElementById('wb-login-modal-backdrop');
  if (existing) existing.remove();
  const item = appState.loginPromptItem;
  if (!item) return;

  const kindLabel = item.scheme_id ? 'NFO' : 'IPO';
  const wrap = document.createElement('div');
  wrap.innerHTML = `
  <div class="wb-pdf-modal-backdrop" id="wb-login-modal-backdrop">
    <div class="wb-login-modal" role="dialog" aria-modal="true" aria-labelledby="wb-login-modal-title">
      <div class="wb-login-modal-head">
        <h3 class="wb-login-modal-title" id="wb-login-modal-title">Log in required for email reminders</h3>
        <button type="button" class="wb-btn-bell-outline" id="wb-close-login-modal" title="Close" style="padding: 5px 10px; font-weight: 700;">&times;</button>
      </div>
      <div class="wb-login-modal-body">
        <p class="wb-login-modal-desc">
          Sign in to set a reminder for <strong>${esc(item.name)}</strong> (${kindLabel}) and receive an instant email alert on your registered email address.
        </p>
        <div class="wb-login-modal-actions">
          <button type="button" class="wb-btn-apply-green" id="wb-modal-go-login">Log In to Set Reminder</button>
          <button type="button" class="wb-btn-download-outline" id="wb-modal-go-signup">Create Account</button>
          <button type="button" class="wb-link-inline-btn" id="wb-modal-cancel-login" style="margin-left: auto;">Cancel</button>
        </div>
      </div>
    </div>
  </div>
  `;
  const el = wrap.firstElementChild;
  if (!el) return;
  document.body.appendChild(el);

    const closeModal = () => {
    appState.loginPromptItem = null;
  syncLoginModalDom();
    };
  el.querySelector('#wb-close-login-modal').onclick = closeModal;
  el.querySelector('#wb-modal-cancel-login').onclick = closeModal;
    el.onclick = (e) => { if (e.target === el) closeModal(); };
    el.querySelector('#wb-modal-go-login').onclick = () => triggerDiscourseLogin(false);
    el.querySelector('#wb-modal-go-signup').onclick = () => triggerDiscourseLogin(true);
  }

  function isReminded(slugOrName) {
    const key = String(slugOrName || '').toLowerCase();
    return appState.reminders.some(r => String(r.slug || r.name).toLowerCase() === key);
  }

  function buildReminderPayload(item) {
    const isNfo = !!(item.scheme_id || item.amc || item.kind === 'nfo' || item.kind === 'NFO');
  const slug = item.slug || item.scheme_id || item.name;
  return {
    slug: String(slug || ''),
  name: String(item.name || slug || ''),
  kind: isNfo ? 'NFO' : 'IPO',
  category: isNfo ? (item.amc || item.category || '') : (item.category || ''),
  open_date: isNfo ? (item.launch_date || '') : (item.open || ''),
  close_date: isNfo ? (item.closure_date || '') : (item.close || ''),
  price_band: isNfo ? (item.nav_price || '') : (item.price || item.offer_price || ''),
  status_label: item.status || ''
    };
  }

  async function handleReminderAction(item) {
    if (!item) return;
  const domAnon = document.documentElement.classList.contains('anon');
  if (!appState.authChecked || (domAnon && appState.currentUser) || (!domAnon && !appState.currentUser)) {
    await refreshUserAndReminders(false);
    }

  if (!appState.currentUser) {
    appState.loginPromptItem = item;
  syncLoginModalDom();
  return;
    }

  const payload = buildReminderPayload(item);
  const key = String(payload.slug || payload.name).toLowerCase();
  const removing = isReminded(key) || isReminded(payload.name);
  const csrf = await ensureCsrfToken();

  try {
      const res = await fetch(removing ? `/wisbees/reminders?slug=${encodeURIComponent(payload.slug)}&name=${encodeURIComponent(payload.name)}` : '/wisbees/reminders', {
    method: removing ? 'DELETE' : 'POST',
  credentials: 'same-origin',
  headers: {
    'Content-Type': 'application/json',
  'Accept': 'application/json',
  'X-CSRF-Token': csrf
        },
  body: removing ? undefined : JSON.stringify({reminder: payload })
      });

  if (res.status === 401 || res.status === 403) {
        const errBody = await res.json().catch(() => ({ }));
  if (errBody && errBody.errors && !appState.currentUser) {
    appState.loginPromptItem = item;
  syncLoginModalDom();
  return;
        }
  // Fallback: refresh auth check to confirm if session expired
  await refreshUserAndReminders(true);
  if (!appState.currentUser) {
    appState.loginPromptItem = item;
  syncLoginModalDom();
  return;
        }
  showToast('Could not update reminder. Please refresh the page and try again.', 'error');
  return;
      }

  const data = await res.json();
  if (Array.isArray(data.reminders)) {
    appState.reminders = data.reminders;
      }
  rerenderCurrentView();

  if (removing) {
    showToast(`Reminder removed for ${payload.name}.`, 'success');
      } else if (data.email_sent) {
    showToast(`Reminder set for ${payload.name}! Email sent to ${data.email || appState.currentUser.email || 'your account'}.`, 'success');
      } else if (data.already_emailed_today) {
    showToast(`Reminder saved for ${payload.name}! Today's email already sent — next daily update arrives tomorrow.`, 'success');
      } else {
    showToast(`Reminder saved for ${payload.name}.`, 'success');
      }
    } catch (err) {
    showToast('Network error while saving reminder. Please try again.', 'error');
    }
  }

  function esc(s) {
    if (s === null || s === undefined) return '';
  return String(s)
  .replace(/&/g, '&amp;')
  .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
  .replace(/"/g, '&quot;');
  }

function normCompanyKey(name) {
  return String(name || '')
    .toLowerCase()
    .replace(/\(india\)/g, ' ')
    .replace(/\b(limited|ltd|private|pvt|india|ipo)\b\.?/g, ' ')
    .replace(/[^a-z0-9]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function parseDisplayDate(str) {
  if (!str) return null;
  const s = String(str).trim();
  if (/to be announced|tba|post|t\+3|—/i.test(s)) return null;
  const m = s.match(/^(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})$/);
  if (m) {
    const months = { jan: 0, feb: 1, mar: 2, apr: 3, may: 4, jun: 5, jul: 6, aug: 7, sep: 8, oct: 9, nov: 10, dec: 11 };
    const mon = months[m[2].toLowerCase()];
    if (mon !== undefined) {
      return new Date(Number(m[3]), mon, Number(m[1]));
    }
  }
  const iso = s.match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (iso) {
    return new Date(Number(iso[1]), Number(iso[2]) - 1, Number(iso[3]));
  }
  const d = new Date(s);
  return isNaN(d.getTime()) ? null : new Date(d.getFullYear(), d.getMonth(), d.getDate());
}

function formatShortDate(str) {
  const dt = parseDisplayDate(str);
  if (!dt) return str || 'TBA';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const dd = String(dt.getDate()).padStart(2, '0');
  return `${dd} ${months[dt.getMonth()]}`;
}

function todayMidnight() {
  const now = new Date();
  return new Date(now.getFullYear(), now.getMonth(), now.getDate());
}

function diffDays(a, b) {
  return Math.round((a.getTime() - b.getTime()) / (1000 * 60 * 60 * 24));
}

function computeStatusNotice(item) {
  const today = todayMidnight();
  const openDt = parseDisplayDate(item.open || item.launch_date);
  const closeDt = parseDisplayDate(item.close || item.closure_date);
  if (openDt && openDt > today) {
    const d = diffDays(openDt, today);
    const prefix = /pre-apply/i.test(item.banner_text || '') ? 'Pre-apply · ' : '';
    return `${prefix}Opens in ${d} day${d === 1 ? '' : 's'}`;
  }
  if (closeDt) {
    const d = diffDays(closeDt, today);
    if (d === 0) return 'Closes today';
    if (d === 1) return 'Closes tomorrow';
    if (d > 1) return `Closes in ${d} days`;
    return 'Recently closed';
  }
  if (item.banner_text) return item.banner_text;
  return 'Open for bidding';
}

function fmtCrore(val) {
  if (val === null || val === undefined || isNaN(Number(val))) return '—';
  const n = Number(val);
  const absStr = Math.abs(n).toLocaleString('en-IN', { maximumFractionDigits: 2 });
  return (n < 0 ? '-₹' : '₹') + absStr + ' Cr';
}

function normalizeLiveData(raw) {
  const seenOpenKeys = new Set();
  const openList = [];
  (raw.open_ipos || []).forEach(item => {
    const key = normCompanyKey(item.name || item.full_name);
    const tUrl = item.topic_url || '';
    const dedupKey = tUrl || key || item.slug;
    if (dedupKey && seenOpenKeys.has(dedupKey)) return;
    if (dedupKey) seenOpenKeys.add(dedupKey);
    if (key) seenOpenKeys.add(key);
    openList.push(item);
  });

  const closedList = raw.closed_ipos || [];
  const listedList = closedList.filter(c =>
    c.status === 'LISTED' ||
    (c.listing_return !== null && c.listing_return !== undefined) ||
    (c.listing_price && c.listing_price !== '—' && c.listing_price !== '-')
  );

  return {
    scraped_at: raw.scraped_at || '',
    scraped_at_iso: raw.scraped_at_iso || '',
    sources: raw.sources || [],
    stats: raw.stats || {},
    open_ipos: openList,
    upcoming_ipos: raw.upcoming_ipos || [],
    closed_ipos: closedList,
    listed_ipos: listedList,
    nfos: raw.nfos || [],
    sebi_filings: raw.sebi_filings || [],
    tag_urls: raw.tag_urls || {}
  };
}

function fetchLiveDashboardData() {
  fetch('/ipo_dashboard_data.json?t=' + Date.now(), { cache: 'no-store' })
    .then(res => {
      if (!res.ok) throw new Error('HTTP ' + res.status);
      return res.json();
    })
    .then(json => {
      appState.data = normalizeLiveData(json);
      appState.loading = false;
      appState.loadError = null;
      rerenderCurrentView();
    })
    .catch(err => {
      console.error("Failed loading /ipo_dashboard_data.json:", err);
      appState.loading = false;
      appState.loadError = 'Unable to load live IPO/NFO market data right now.';
      rerenderCurrentView();
    });

  // Also pull recent WisBees Discourse topic stats (replies & views)
  fetch('/c/ipo-nfo/5.json?per_page=100')
    .then(r => r.ok ? r.json() : null)
    .then(json => {
      if (json && json.topic_list && Array.isArray(json.topic_list.topics)) {
        const map = {};
        json.topic_list.topics.forEach(t => {
          const url = `/t/${t.id}`;
          map[url] = {
            id: t.id,
            title: t.title,
            replies: Math.max(0, (t.posts_count || 1) - 1),
            views: t.views || 0,
            slug: t.slug
          };
        });
        appState.forumTopicsByUrl = map;
        if (appState.activeDossierSlug || appState.activeNfoSlug) {
          rerenderCurrentView();
        }
      }
    })
    .catch(() => { });
}

function renderPdfModalHtml() {
  const m = appState.activePdfModal;
  if (!m) return '';
  return `
      <div class="wb-pdf-modal-backdrop" id="wb-pdf-modal-backdrop">
        <div class="wb-pdf-modal" role="dialog" aria-modal="true">
          <div class="wb-pdf-modal-head">
            <h3 class="wb-pdf-modal-title">${esc(m.title)} &mdash; Scheme Information Document (SID)</h3>
            <div style="display: flex; align-items: center; gap: 8px; flex-shrink: 0;">
              ${m.nfoKey ? `<button class="wb-btn-download-outline wb-nfo-btn-link" data-nfo="${esc(m.nfoKey)}" id="wb-modal-open-dossier">Full NFO Dossier</button>` : ''}
              <a href="${esc(m.url)}" download="${esc(m.filename || 'sid.pdf')}" class="wb-btn-apply-green">Download PDF &darr;</a>
              <button class="wb-btn-bell-outline" id="wb-close-pdf-modal" title="Close" style="padding: 6px 10px; font-weight: 700;">&times;</button>
            </div>
          </div>
          <div class="wb-pdf-modal-body">
            <iframe class="wb-pdf-iframe" src="${esc(m.url)}#view=FitH" title="${esc(m.title)} SID PDF"></iframe>
          </div>
        </div>
      </div>
    `;
}

function syncPdfModalDom() {
  const existing = document.getElementById('wb-pdf-modal-backdrop');
  if (existing) existing.remove();
  if (!appState.activePdfModal) return;
  const wrap = document.createElement('div');
  wrap.innerHTML = renderPdfModalHtml();
  const el = wrap.firstElementChild;
  if (!el) return;
  document.body.appendChild(el);

  const closeBtn = el.querySelector('#wb-close-pdf-modal');
  if (closeBtn) {
    closeBtn.onclick = function () {
      appState.activePdfModal = null;
      syncPdfModalDom();
    };
  }
  el.onclick = function (e) {
    if (e.target === el) {
      appState.activePdfModal = null;
      syncPdfModalDom();
    }
  };
  const dossierBtn = el.querySelector('#wb-modal-open-dossier');
  if (dossierBtn) {
    dossierBtn.onclick = function (e) {
      e.preventDefault();
      const k = this.getAttribute('data-nfo');
      appState.activePdfModal = null;
      syncPdfModalDom();
      if (k) {
        appState.activeNfoSlug = k;
        appState.activeDossierSlug = null;
        updateUrlState({ nfo: k });
        rerenderCurrentView();
        window.scrollTo({ top: 0, behavior: 'smooth' });
      }
    };
  }
}

function applyUrlParams() {
  try {
    const sp = new URLSearchParams(window.location.search);
    const nfoParam = sp.get('nfo');
    const ipoParam = sp.get('ipo');
    const tabParam = sp.get('tab');
    if (nfoParam) {
      appState.activeNfoSlug = nfoParam;
      appState.activeDossierSlug = null;
    } else if (ipoParam) {
      appState.activeDossierSlug = ipoParam;
      appState.activeNfoSlug = null;
    } else if (tabParam) {
      appState.activeTab = tabParam;
    }
  } catch (e) { }
}
applyUrlParams();

function updateUrlState(params) {
  try {
    const url = new URL(window.location.href);
    url.searchParams.delete('nfo');
    url.searchParams.delete('ipo');
    url.searchParams.delete('tab');
    if (params && params.nfo) url.searchParams.set('nfo', params.nfo);
    else if (params && params.ipo) url.searchParams.set('ipo', params.ipo);
    else if (params && params.tab && params.tab !== 'overview') url.searchParams.set('tab', params.tab);
    window.history.replaceState({}, '', url.pathname + url.search);
  } catch (e) { }
}

function rerenderCurrentView() {
  const mountPoint = document.getElementById('wisbees-root-container');
  if (!mountPoint || mountPoint.style.display === 'none') return;
  if (appState.activeNfoSlug) {
    mountPoint.innerHTML = renderNfoDossierHtml(appState.activeNfoSlug);
  } else if (appState.activeDossierSlug) {
    mountPoint.innerHTML = renderDossierHtml(appState.activeDossierSlug);
  } else {
    mountPoint.innerHTML = renderDashboardHtml();
  }
  attachEventListeners();
  syncPdfModalDom();
}

function findIpoBySlug(slug) {
  if (!appState.data || !slug) return null;
  const pools = [
    ...(appState.data.open_ipos || []),
    ...(appState.data.upcoming_ipos || []),
    ...(appState.data.closed_ipos || [])
  ];
  return pools.find(i => i.slug === slug) || null;
}

function findNfoByKey(key) {
  if (!appState.data || !key) return null;
  return (appState.data.nfos || []).find(n => String(n.scheme_id) === String(key) || n.slug === key) || null;
}

// --------------------------------------------------------------------------
// SVG ILLUSTRATIONS & HELPERS
// --------------------------------------------------------------------------
const beeSvg = `
    <svg class="wb-tl-bee-icon" viewBox="0 0 40 40" fill="none" xmlns="http://www.w3.org/2000/svg">
      <ellipse cx="14" cy="12" rx="7" ry="5" fill="#bae6fd" opacity="0.8" transform="rotate(-30 14 12)"/>
      <ellipse cx="26" cy="12" rx="7" ry="5" fill="#bae6fd" opacity="0.8" transform="rotate(30 26 12)"/>
      <ellipse cx="20" cy="22" rx="11" ry="9" fill="#facc15"/>
      <path d="M17 14v16M23 14v16" stroke="#1e293b" stroke-width="2.5" stroke-linecap="round"/>
      <circle cx="28" cy="19" r="4.5" fill="#1e293b"/>
      <path d="M29 15l3-4M31 16l4-2" stroke="#1e293b" stroke-width="1.5" stroke-linecap="round"/>
    </svg>
  `;

const emptyBeeSvg = `
    <svg width="120" height="80" viewBox="0 0 120 80" fill="none" xmlns="http://www.w3.org/2000/svg">
      <rect x="25" y="25" width="70" height="45" rx="8" fill="#ffffff" stroke="#e2e8f0" stroke-width="1.5"/>
      <rect x="35" y="48" width="8" height="15" rx="2" fill="#0f766e" opacity="0.7"/>
      <rect x="48" y="40" width="8" height="23" rx="2" fill="#0f766e" opacity="0.85"/>
      <rect x="61" y="32" width="8" height="31" rx="2" fill="#0f766e"/>
      <path d="M35 52L52 38L65 44L82 25" stroke="#ea580c" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>
      <ellipse cx="86" cy="22" rx="7" ry="5" fill="#facc15"/>
      <path d="M84 18v8M88 18v8" stroke="#0f172a" stroke-width="1.5"/>
      <ellipse cx="83" cy="15" rx="4" ry="3" fill="#bae6fd" opacity="0.8"/>
      <circle cx="91" cy="20" r="2.5" fill="#0f172a"/>
    </svg>
  `;

const bellSvg = (size) => `
    <svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d="M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9"></path>
      <path d="M13.73 21a2 2 0 0 1-3.46 0"></path>
    </svg>
  `;

function renderAvatarHtml(name, logoUrl, large) {
  const mono = (String(name || '?').trim().charAt(0) || '?').toUpperCase();
  const cls = large ? 'wb-dossier-monogram' : 'wb-company-avatar-box';
  if (logoUrl && /^https?:\/\//i.test(logoUrl)) {
    const imgCls = large ? 'wb-dossier-logo-img' : 'wb-company-logo-img';
    return `<img class="${imgCls}" src="${esc(logoUrl)}" alt="${esc(name)}" onerror="this.style.display='none';this.nextElementSibling.style.display='flex';"><div class="${cls}" style="display:none;">${esc(mono)}</div>`;
  }
  return `<div class="${cls}">${esc(mono)}</div>`;
}

// --------------------------------------------------------------------------
// RENDER FINANCIALS CHART HELPER (TRUE ZERO-AXIS BIDIRECTIONAL DOWN/UP GRAPH)
// --------------------------------------------------------------------------
function renderFinChartHtml(financials, selectedMetric) {
  if (!Array.isArray(financials) || !financials.length) {
    return '';
  }
  const active = financials.find(f => f.metric === selectedMetric) || financials[0];
  const yearly = active.yearly || {};
  const years = Object.keys(yearly).sort();
  if (!years.length) {
    return `<div class="wb-body-text" style="padding:20px 0;">Yearly values unavailable for ${esc(active.metric)}.</div>`;
  }
  const vals = years.map(y => Number(yearly[y] || 0));
  const maxAbs = Math.max(1, ...vals.map(v => Math.abs(v)));
  const allPos = vals.every(v => v >= 0);
  const allNeg = vals.every(v => v < 0);

  if (allPos) {
    return `
        <div class="wb-chart-pos-stage">
          ${years.map((yr, idx) => {
      const val = vals[idx];
      const barH = Math.max(10, Math.round((val / maxAbs) * 120));
      const fyLabel = /^20\d{2}$/.test(yr) ? `FY${yr.slice(-2)}` : yr;
      return `
              <div class="wb-bar-col-up">
                <span class="wb-bar-value">${esc(fmtCrore(val))}</span>
                <div class="wb-bar-green" style="height: ${barH}px;"></div>
                <span class="wb-bar-axis-line"></span>
                <span class="wb-bar-label">${esc(fyLabel)}</span>
              </div>
            `;
    }).join('')}
        </div>
      `;
  }

  if (allNeg) {
    return `
        <div class="wb-chart-neg-stage">
          ${years.map((yr, idx) => {
      const val = vals[idx];
      const barH = Math.max(14, Math.round((Math.abs(val) / maxAbs) * 118));
      const fyLabel = /^20\d{2}$/.test(yr) ? `FY${yr.slice(-2)}` : yr;
      return `
              <div class="wb-bar-col-down">
                <span class="wb-bar-label wb-bar-label-top">${esc(fyLabel)}</span>
                <span class="wb-bar-axis-line"></span>
                <div class="wb-bar-green neg down" style="height: ${barH}px;"></div>
                <span class="wb-bar-value neg">${esc(fmtCrore(val))}</span>
              </div>
            `;
    }).join('')}
        </div>
      `;
  }

  // Mixed positive & negative years: zero line right in the middle
  return `
      <div class="wb-chart-mixed-stage">
        ${years.map((yr, idx) => {
    const val = vals[idx];
    const isNeg = val < 0;
    const barH = Math.max(10, Math.round((Math.abs(val) / maxAbs) * 76));
    const fyLabel = /^20\d{2}$/.test(yr) ? `FY${yr.slice(-2)}` : yr;
    return `
            <div class="wb-bar-col-mixed">
              <div class="wb-bar-half-up">
                ${!isNeg ? `<span class="wb-bar-value">${esc(fmtCrore(val))}</span><div class="wb-bar-green" style="height: ${barH}px;"></div>` : ''}
              </div>
              <span class="wb-bar-axis-line"></span>
              <div class="wb-bar-half-down">
                ${isNeg ? `<div class="wb-bar-green neg down" style="height: ${barH}px;"></div><span class="wb-bar-value neg">${esc(fmtCrore(val))}</span>` : ''}
              </div>
              <span class="wb-bar-label" style="margin-top: 8px;">${esc(fyLabel)}</span>
            </div>
          `;
  }).join('')}
      </div>
    `;
}

// --------------------------------------------------------------------------
// RENDER LIVE TIMELINE WITH DYNAMIC CUTE BEE POSITION
// --------------------------------------------------------------------------
function renderTimelineHtml(item) {
  const today = todayMidnight();
  const openDt = parseDisplayDate(item.open);
  const closeDt = parseDisplayDate(item.close);
  const allotDt = parseDisplayDate(item.allotment);
  const listDt = parseDisplayDate(item.listing);

  const nodes = [
    { key: 'pre', title: 'Pre-apply', date: openDt && openDt > today ? 'Open' : 'Done', done: true },
    { key: 'open', title: 'Bid start', date: item.open || 'TBA', done: !!(openDt && openDt <= today) },
    { key: 'close', title: 'Bid end', date: item.close || 'TBA', done: !!(closeDt && closeDt <= today) },
    { key: 'allot', title: 'Allotment', date: item.allotment || 'TBA', done: !!(allotDt && allotDt <= today) },
    { key: 'funds', title: 'Release of funds', date: item.allotment || 'TBA', done: !!(allotDt && allotDt < today) },
    { key: 'demat', title: 'Demat transfer', date: item.listing && item.listing !== '—' ? item.listing : 'TBA', done: !!(listDt && listDt <= today) },
    { key: 'list', title: 'Listing', date: item.listing && item.listing !== '—' ? item.listing : 'TBA', done: !!(listDt && listDt <= today), isListing: true }
  ];

  // Pick bee position: latest "in progress" or active step
  let beeIdx = 1;
  if (String(item.status).toUpperCase() === 'UPCOMING') {
    beeIdx = 0;
  } else if (listDt && listDt <= today) {
    beeIdx = 6;
  } else if (allotDt && allotDt < today) {
    beeIdx = 4;
  } else if (allotDt && allotDt <= today) {
    beeIdx = 3;
  } else if (closeDt && closeDt < today) {
    beeIdx = 3;
  } else if (closeDt && closeDt.getTime() === today.getTime()) {
    beeIdx = 2;
  } else if (openDt && openDt <= today) {
    beeIdx = 1;
  }

  let maxDoneIdx = 0;
  nodes.forEach((n, idx) => {
    if (n.done) maxDoneIdx = idx;
  });
  const progressIdx = Math.max(beeIdx, maxDoneIdx);
  const progressRatio = nodes.length > 1 ? (progressIdx / (nodes.length - 1)) : 0;

  return `<div class="wb-timeline-progress" style="width: calc((100% - 70px) * ${progressRatio.toFixed(4)});"></div>` + nodes.map((n, idx) => `
      <div class="wb-tl-node ${n.done ? 'done' : ''} ${n.isListing ? 'listing' : ''}">
        <div class="wb-tl-circle">
          ${idx === beeIdx ? beeSvg : ''}
        </div>
        <div class="wb-tl-title">${esc(n.title)}</div>
        <div class="wb-tl-date">${esc(n.date)}</div>
      </div>
    `).join('');
}

// --------------------------------------------------------------------------
// RENDER SINGLE IPO DOSSIER (LIVE SCRAPED DATA)
// --------------------------------------------------------------------------
function renderDossierHtml(slug) {
  const item = findIpoBySlug(slug);
  if (!item) {
    return `
        <div class="wb-dossier-wrap">
          <div class="wb-breadcrumb-bar">
            <a href="/" data-action="go-home">Home</a> <span>&gt;</span> <span class="wb-breadcrumb-cur">IPO Not Found</span>
          </div>
          <div class="wb-empty-state-box">
            ${emptyBeeSvg}
            <h4 class="wb-empty-title">IPO record not found</h4>
            <p class="wb-empty-desc">Could not locate this issue in the live feed.</p>
            <button class="wb-btn-orange-pill" data-action="go-home">Back to IPOs &amp; NFOs</button>
          </div>
        </div>
      `;
  }

  const status = String(item.status || 'OPEN').toUpperCase();
  const statusLabel = status === 'ACTIVE' ? 'Open' : (status === 'LISTED' ? 'Listed' : (status === 'UPCOMING' ? 'Upcoming' : 'Closed'));
  const statusSection = status === 'UPCOMING' ? 'Upcoming IPOs' : (status === 'CLOSED' || status === 'LISTED' ? 'Closed IPOs' : 'Open IPOs');

  const sebi = item.sebi || {};
  const docUrl = sebi.full_pdf_url || item.prospectus_url || item.doc || sebi.filing_url || item.prospectus_zip_url || '';
  const docLabel = sebi.filing_type ? `Download ${sebi.filing_type}` : 'Download RHP';
  const bseApplyUrl = item.bse_url || 'https://www.bseindia.com/markets/publicissues/ipoissues?id=1&Type=P';

  const fins = Array.isArray(item.financials) ? item.financials : [];
  const activeFinMetric = (appState.activeFinTab && fins.some(f => f.metric === appState.activeFinTab))
    ? appState.activeFinTab
    : (fins[0] ? fins[0].metric : null);

  const strengths = Array.isArray(item.strengths) ? item.strengths : [];
  const risks = Array.isArray(item.risks) ? item.risks : [];
  const subRates = Array.isArray(item.subscription_rates) ? item.subscription_rates : [];
  const objectives = Array.isArray(item.objectives) ? item.objectives : [];
  const aboutText = (item.about && item.about.summary) ? item.about.summary : `${item.full_name || item.name} public offering details sourced live from BSE India, Groww & SEBI filings.`;
  const exchangeStr = (Array.isArray(item.listed_on) && item.listed_on.length) ? item.listed_on.join(', ') : (item.bse_scrip_code ? `BSE (${item.bse_scrip_code})` : 'BSE / NSE');
  const reminded = isReminded(item.slug || item.name);

  const topicStat = item.topic_url ? appState.forumTopicsByUrl[item.topic_url] : null;
  const isClosedOrListed = (status === 'CLOSED' || status === 'LISTED');

  return `
      <div class="wb-dossier-wrap" id="wb-dossier--${esc(item.slug)}">
        <!-- Breadcrumb Navigation -->
        <div class="wb-breadcrumb-bar">
          <a href="/" data-action="go-home">Home</a>
          <span>&gt;</span>
          <a href="/" data-action="go-home">IPOs</a>
          <span>&gt;</span>
          <a href="#" class="wb-subnav-btn" data-tab="${status === 'UPCOMING' ? 'upcoming' : (isClosedOrListed ? 'closed' : 'open')}">${esc(statusSection)}</a>
          <span>&gt;</span>
          <span class="wb-breadcrumb-cur">${esc(item.name)}</span>
        </div>

        <!-- Top Card -->
        <div class="wb-dossier-top-card">
          <div class="wb-dossier-card-head">
            <div class="wb-dossier-info-left">
              ${renderAvatarHtml(item.name, item.logo_url, true)}
              <div>
                <h1 class="wb-dossier-name">${esc(item.full_name || item.name)} IPO</h1>
                <div class="wb-dossier-badges-row">
                  <span class="wb-pill-badge-main">${esc(statusLabel)}</span>
                  <span class="wb-pill-badge-main">${esc(item.type || 'Mainboard')}</span>
                  ${item.symbol ? `<span class="wb-pill-badge-sub">${esc(item.symbol)}</span>` : ''}
                  ${item.listing_return !== null && item.listing_return !== undefined ? `
                    <span class="${Number(item.listing_return) >= 0 ? 'wb-pill-badge-gain' : 'wb-pill-badge-loss'}">
                      ${Number(item.listing_return) >= 0 ? '+' : ''}${Number(item.listing_return).toFixed(2)}% listing
                    </span>
                  ` : ''}
                </div>
              </div>
            </div>
            <div class="wb-dossier-actions-right">
              <button class="wb-btn-bell-outline ${reminded ? 'active' : ''}" title="${reminded ? 'Remove Reminder' : 'Set Reminder'}" data-remind-slug="${esc(item.slug)}">
                ${bellSvg(15)}
              </button>
              ${docUrl ? `
                <a href="${esc(docUrl)}" target="_blank" rel="noopener" class="wb-btn-download-outline">
                  <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                    <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"></path>
                    <polyline points="7 10 12 15 17 10"></polyline>
                    <line x1="12" y1="15" x2="12" y2="3"></line>
                  </svg>
                  ${esc(docLabel)} &darr;
                </a>
              ` : ''}
              <a href="${esc(bseApplyUrl)}" target="_blank" rel="noopener" class="wb-btn-apply-green">${isClosedOrListed ? 'View on BSE' : 'Apply BSE'}</a>
            </div>
          </div>

          <!-- 4 Key Metrics -->
          <div class="wb-dossier-4kpi-row">
            <div class="wb-dossier-kpi-block">
              <span class="lbl">Offer price</span>
              <span class="val">${esc(item.price || item.issue_price || 'TBA')}</span>
            </div>
            <div class="wb-dossier-kpi-block">
              <span class="lbl">${isClosedOrListed && item.listing_price && item.listing_price !== '—' ? 'Listing price' : 'Issue size'}</span>
              <span class="val">${isClosedOrListed && item.listing_price && item.listing_price !== '—' ? esc(item.listing_price) : esc(item.issue_size || item.size || 'TBA')}</span>
            </div>
            <div class="wb-dossier-kpi-block">
              <span class="lbl">Opens</span>
              <span class="val">${esc(item.open || item.date || 'TBA')}</span>
            </div>
            <div class="wb-dossier-kpi-block">
              <span class="lbl">Closes</span>
              <span class="val">${esc(item.close || 'TBA')}</span>
            </div>
          </div>
        </div>

        <!-- 2-Column Content Layout -->
        <div class="wb-dossier-2col">
          <!-- Left Column -->
          <div class="wb-dossier-left-col">
            <!-- Card 1: IPO Timeline -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title" style="margin-bottom: 20px;">IPO timeline</h3>
              <div class="wb-timeline-track-wrap">
                ${renderTimelineHtml(item)}
              </div>
            </div>

            <!-- Card 2: IPO Details Grid -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title" style="margin-bottom: 18px;">IPO details</h3>
              <div class="wb-detail-grid-3">
                <div>
                  <div class="wb-detail-lbl">Lot size</div>
                  <div class="wb-detail-val">${esc(item.lot_size || 'TBA')}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">Minimum investment</div>
                  <div class="wb-detail-val">${esc(item.min_investment || 'TBA')}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">Face value</div>
                  <div class="wb-detail-val">${esc(item.face_value || '—')}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">Listing at</div>
                  <div class="wb-detail-val">${esc(exchangeStr)}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">Registrar</div>
                  <div class="wb-detail-val">${esc(item.registrar || 'TBA')}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">IPO document</div>
                  ${docUrl ? `
                    <a href="${esc(docUrl)}" target="_blank" rel="noopener" style="font-size: 14.5px; font-weight: 600; color: #0f766e; text-decoration: none; display: inline-flex; align-items: center; gap: 4px;">
                      ${esc(sebi.filing_type || 'RHP')} PDF &nearr;
                    </a>
                  ` : `<span class="wb-detail-val">Pending</span>`}
                </div>
              </div>
            </div>

            <!-- Card 3: Financials Bar Chart (Live Scraped Financials) -->
            <div class="wb-widget-white-card">
              <div style="display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 10px; margin-bottom: 6px;">
                <h3 class="wb-widget-title" style="margin: 0;">Financials</h3>
                ${fins.length ? `
                  <div style="display: flex; gap: 6px; flex-wrap: wrap;">
                    ${fins.map(f => `
                      <button class="wb-seg-btn wb-fin-tab-btn ${activeFinMetric === f.metric ? 'active' : ''}" data-fin="${esc(f.metric)}" style="padding: 4px 12px; font-size: 12px;">${esc(f.metric)}</button>
                    `).join('')}
                  </div>
                ` : ''}
              </div>
              <div style="font-size: 12.5px; color: #64748b; margin-bottom: 12px;">
                ${fins.length ? `Restated financials in ₹ Cr (${esc(item.source || 'DRHP / RHP')})` : 'Detailed 3-year financial statements will appear once RHP is published.'}
              </div>
              ${fins.length ? `
                <div class="wb-barchart-container" data-slug="${esc(item.slug)}">
                  ${renderFinChartHtml(fins, activeFinMetric)}
                </div>
              ` : ''}
            </div>

            <!-- Card 4: Strengths & Risks -->
            ${(strengths.length || risks.length) ? `
              <div class="wb-widget-white-card">
                <div style="display: flex; justify-content: space-between; align-items: center; margin-bottom: 14px;">
                  <h3 class="wb-widget-title" style="margin: 0;">Strengths &amp; risks</h3>
                  <div style="display: flex; gap: 6px;">
                    <button class="wb-seg-btn wb-sr-tab-btn ${appState.activeSrTab === 'strengths' ? 'active' : ''}" data-sr="strengths" style="padding: 4px 12px; font-size: 12px;">Strengths (${strengths.length})</button>
                    <button class="wb-seg-btn wb-sr-tab-btn ${appState.activeSrTab === 'risks' ? 'active' : ''}" data-sr="risks" style="padding: 4px 12px; font-size: 12px;">Risks (${risks.length})</button>
                  </div>
                </div>
                <ul class="wb-sr-list wb-sr-content">
                  ${(appState.activeSrTab === 'risks' ? (risks.length ? risks : ['No major risk factors summarized yet.']) : (strengths.length ? strengths : ['No strengths summarized yet.'])).slice(0, 6).map(txt => `
                    <li class="wb-sr-item">
                      <span class="wb-sr-dot ${appState.activeSrTab === 'risks' ? 'risk' : 'pro'}"></span>
                      <span>${esc(txt)}</span>
                    </li>
                  `).join('')}
                </ul>
              </div>
            ` : ''}

            <!-- Card 4B: Objects of the Issue (if present) -->
            ${objectives.length ? `
              <div class="wb-widget-white-card">
                <h3 class="wb-widget-title">Objects of the issue</h3>
                <div class="wb-dash-table-wrap">
                  <table class="wb-dash-table">
                    <thead>
                      <tr>
                        <th>Particulars</th>
                        <th style="text-align: right;">Amount</th>
                      </tr>
                    </thead>
                    <tbody>
                      ${objectives.map(o => `
                        <tr>
                          <td>${esc(o.item)}</td>
                          <td style="text-align: right; font-weight: 600; white-space: nowrap;">${esc(o.amount_cr === '[.]' ? 'TBA' : o.amount_cr)}</td>
                        </tr>
                      `).join('')}
                    </tbody>
                  </table>
                </div>
              </div>
            ` : ''}

            <!-- Card 5: About the Company -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title">About the company</h3>
              <p class="wb-body-text">${esc(aboutText)}</p>
              ${item.lead_managers ? `<p class="wb-body-text" style="margin-top: 10px; font-size: 12.5px; color: #64748b;"><strong>Lead Managers:</strong> ${esc(item.lead_managers)}</p>` : ''}
            </div>
          </div>

          <!-- Right Column -->
          <div class="wb-dossier-right-col">
            <!-- Get Notified Card -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title">Get notified</h3>
              <p style="font-size: 13px; color: #64748b; margin: 0 0 14px 0; line-height: 1.45;">
                ${reminded
      ? `Reminder is active for ${esc(item.name)}. We will highlight key dates in your dashboard.`
      : 'Set a reminder and we will alert you when bidding closes, allotment is out and the stock lists.'}
              </p>
              <button class="wb-btn-orange-remind-full" data-remind-slug="${esc(item.slug)}">
                ${bellSvg(16)}
                ${reminded ? 'Reminder Set ✓' : 'Remind me'}
              </button>
              <a href="${esc(bseApplyUrl)}" target="_blank" rel="noopener" class="wb-btn-apply-green" style="display: block; text-align: center; width: 100%; box-sizing: border-box; padding: 10px;">${isClosedOrListed ? 'View BSE Notice' : 'Apply BSE'}</a>
            </div>

            <!-- Live Subscription Status -->
            <div class="wb-widget-white-card">
              <div style="display: flex; justify-content: space-between; align-items: center; margin-bottom: 12px;">
                <h3 class="wb-widget-title" style="margin: 0;">Subscription status</h3>
                ${item.subscription_total !== null && item.subscription_total !== undefined ? `
                  <span class="wb-sec-count-badge">${Number(item.subscription_total).toFixed(2)}x Total</span>
                ` : ''}
              </div>
              ${subRates.length ? `
                <div class="wb-sub-list">
                  ${(() => {
        const maxR = Math.max(1, ...subRates.map(r => Number(r.rate || 0)));
        return subRates.map(r => {
          const val = Number(r.rate || 0);
          const pct = Math.min(100, Math.max(4, Math.round((val / maxR) * 100)));
          return `
                        <div>
                          <div class="wb-sub-row-head">
                            <span>${esc(r.category_name || r.category)}</span>
                            <strong>${val.toFixed(2)}x</strong>
                          </div>
                          <div class="wb-sub-track">
                            <div class="wb-sub-fill" style="width: ${pct}%;"></div>
                          </div>
                        </div>
                      `;
        }).join('');
      })()}
                </div>
              ` : `
                <p style="font-size: 13.5px; color: #64748b; margin: 0; line-height: 1.5;">
                  ${esc(item.demand || 'Live subscription data appears here once bidding starts.')}
                </p>
              `}
            </div>

            <!-- Forum Discussions -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title" style="margin-bottom: 12px;">Forum discussions</h3>
              ${item.topic_url ? `
                <div style="padding-bottom: 10px; margin-bottom: 10px; border-bottom: 1px solid #f1f5f9;">
                  <a href="${esc(item.topic_url)}" class="wb-company-btn-link" style="display: block; margin-bottom: 4px; text-decoration: none;">
                    ${esc(topicStat ? topicStat.title : `${item.name} — RHP Review, Poll & Discussion`)}
                  </a>
                  <div style="font-size: 12px; color: #64748b;">
                    ${topicStat ? `${topicStat.replies} replies &middot; ${topicStat.views} views` : 'Open community thread & poll &rarr;'}
                  </div>
                </div>
              ` : ''}
              <a href="${esc(item.topic_url || '/latest')}" class="wb-btn-outline-pill" style="display: block; text-align: center; text-decoration: none;">
                ${item.topic_url ? 'Join Discussion on WisBees &rarr;' : 'Browse Forum Topics &rarr;'}
              </a>
            </div>
          </div>
        </div>

        ${renderFooterHtml()}
      </div>
    `;
}

function renderNfoTimelineHtml(nfo) {
  const today = todayMidnight();
  const launchDt = parseDisplayDate(nfo.launch_date);
  const earlyDt = parseDisplayDate(nfo.earliest_closure);
  const closeDt = parseDisplayDate(nfo.closure_date);
  const isClosed = String(nfo.status || '').toUpperCase() === 'CLOSED' || (closeDt && closeDt < today);

  const nodes = [
    { title: 'NFO Announced', date: 'Done', done: true },
    { title: 'NFO Opens', date: nfo.launch_date || 'TBA', done: !!(launchDt && launchDt <= today) },
    { title: 'Earliest Close', date: nfo.earliest_closure || '—', done: !!(earlyDt && earlyDt <= today) },
    { title: 'Offer Closes', date: nfo.closure_date || 'TBA', done: isClosed },
    { title: 'Unit Allotment', date: 'T+5 Business Days', done: isClosed, isListing: true }
  ];

  let beeIdx = 1;
  if (isClosed) beeIdx = 4;
  else if (launchDt && launchDt > today) beeIdx = 0;
  else if (closeDt && diffDays(closeDt, today) <= 1) beeIdx = 3;

  let maxDoneIdx = 0;
  nodes.forEach((n, idx) => {
    if (n.done) maxDoneIdx = idx;
  });
  const progressIdx = Math.max(beeIdx, maxDoneIdx);
  const progressRatio = nodes.length > 1 ? (progressIdx / (nodes.length - 1)) : 0;

  return `<div class="wb-timeline-progress" style="width: calc((100% - 70px) * ${progressRatio.toFixed(4)});"></div>` + nodes.map((n, idx) => `
      <div class="wb-tl-node ${n.done ? 'done' : ''} ${n.isListing ? 'listing' : ''}">
        <div class="wb-tl-circle">
          ${idx === beeIdx ? beeSvg : ''}
        </div>
        <div class="wb-tl-title">${esc(n.title)}</div>
        <div class="wb-tl-date">${esc(n.date)}</div>
      </div>
    `).join('');
}

function getLocalSidUrl(nfo) {
  if (!nfo) return '';
  return nfo.local_sid_url || (nfo.scheme_id ? `/nfo-docs/${nfo.scheme_id}.pdf` : '');
}

// --------------------------------------------------------------------------
// RENDER SINGLE NFO DOSSIER (100% IN-SITE WISBEES EXPERIENCE)
// --------------------------------------------------------------------------
function renderNfoDossierHtml(key) {
  const nfo = findNfoByKey(key);
  if (!nfo) {
    return `
        <div class="wb-dossier-wrap">
          <div class="wb-breadcrumb-bar">
            <a href="/" data-action="go-home">Home</a> <span>&gt;</span> <span class="wb-breadcrumb-cur">NFO Not Found</span>
          </div>
          <div class="wb-empty-state-box">
            ${emptyBeeSvg}
            <h4 class="wb-empty-title">NFO scheme not found</h4>
            <button class="wb-btn-orange-pill wb-subnav-btn" data-tab="nfos">Back to Live NFOs</button>
          </div>
        </div>
      `;
  }

  const monogram = (nfo.amc || nfo.name || 'N').charAt(0).toUpperCase();
  const isClosed = nfo.status === 'CLOSED';
  const reminded = isReminded(nfo.scheme_id || nfo.slug);
  const localSid = getLocalSidUrl(nfo);
  const topicStat = nfo.topic_url ? appState.forumTopicsByUrl[nfo.topic_url] : null;
  const otherOpenNfos = (appState.data && appState.data.nfos ? appState.data.nfos : [])
    .filter(x => String(x.scheme_id) !== String(nfo.scheme_id) && x.status !== 'CLOSED')
    .slice(0, 5);

  return `
      <div class="wb-dossier-wrap" id="wb-nfo-dossier--${esc(nfo.scheme_id || nfo.slug)}">
        <div class="wb-breadcrumb-bar">
          <a href="/" data-action="go-home">Home</a>
          <span>&gt;</span>
          <a href="#" class="wb-subnav-btn" data-tab="nfos">NFOs</a>
          <span>&gt;</span>
          <span class="wb-breadcrumb-cur">${esc(nfo.name)}</span>
        </div>

        <div class="wb-dossier-top-card">
          <div class="wb-dossier-card-head">
            <div class="wb-dossier-info-left">
              <div class="wb-dossier-monogram">${esc(monogram)}</div>
              <div>
                <h1 class="wb-dossier-name">${esc(nfo.name)}</h1>
                <div class="wb-dossier-badges-row">
                  <span class="${isClosed ? 'wb-pill-badge-sme' : 'wb-pill-badge-main'}">${esc(nfo.status || 'OPEN')}</span>
                  <span class="wb-pill-badge-main">${esc(nfo.scheme_type || 'NFO')}</span>
                  <span class="wb-pill-badge-sub">${esc(nfo.amc)}</span>
                </div>
              </div>
            </div>
            <div class="wb-dossier-actions-right">
              <button class="wb-btn-bell-outline ${reminded ? 'active' : ''}" data-remind-nfo="${esc(nfo.scheme_id || nfo.slug)}" title="${reminded ? 'Remove Reminder' : 'Set Reminder'}">
                ${bellSvg(15)}
              </button>
              ${localSid ? `
                <button class="wb-btn-download-outline wb-open-sid-modal-btn" data-sid-nfo="${esc(nfo.scheme_id || nfo.slug)}">
                  Read SID PDF
                </button>
                <a href="${esc(localSid)}" download="${esc(nfo.slug || ('nfo-' + nfo.scheme_id))}.pdf" class="wb-btn-apply-green">
                  Download SID &darr;
                </a>
              ` : ''}
            </div>
          </div>

          <div class="wb-dossier-4kpi-row">
            <div class="wb-dossier-kpi-block">
              <span class="lbl">Offer price</span>
              <span class="val">${esc(nfo.offer_price || '₹10')}</span>
            </div>
            <div class="wb-dossier-kpi-block">
              <span class="lbl">Minimum investment</span>
              <span class="val" style="font-size: 14px;">${esc(nfo.min_investment || 'Refer SID')}</span>
            </div>
            <div class="wb-dossier-kpi-block">
              <span class="lbl">Launch date</span>
              <span class="val">${esc(nfo.launch_date || 'TBA')}</span>
            </div>
            <div class="wb-dossier-kpi-block">
              <span class="lbl">Closure date</span>
              <span class="val">${esc(nfo.closure_date || 'TBA')}</span>
            </div>
          </div>
        </div>

        <div class="wb-dossier-2col">
          <div class="wb-dossier-left-col">
            <!-- NFO Timeline -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title" style="margin-bottom: 20px;">NFO timeline</h3>
              <div class="wb-timeline-track-wrap">
                ${renderNfoTimelineHtml(nfo)}
              </div>
            </div>

            <!-- Scheme Specifications Grid -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title" style="margin-bottom: 18px;">Scheme specifications</h3>
              <div class="wb-detail-grid-3">
                <div>
                  <div class="wb-detail-lbl">Mutual Fund / AMC</div>
                  <div class="wb-detail-val">${esc(nfo.amc)}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">Scheme category</div>
                  <div class="wb-detail-val">${esc(nfo.scheme_category || 'Mutual Fund')}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">Scheme type</div>
                  <div class="wb-detail-val">${esc(nfo.scheme_type || 'NFO')}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">Minimum subscription</div>
                  <div class="wb-detail-val">${esc(nfo.min_investment || 'Refer SID')}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">Exit load</div>
                  <div class="wb-detail-val">${esc(nfo.exit_load || 'Refer SID')}</div>
                </div>
                <div>
                  <div class="wb-detail-lbl">Earliest closure</div>
                  <div class="wb-detail-val">${esc(nfo.earliest_closure || '—')}</div>
                </div>
              </div>
            </div>

            <!-- Investment Objective -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title">Investment objective</h3>
              <p class="wb-body-text">${esc(nfo.objective || 'Refer the Scheme Information Document (SID) embedded below for complete investment objective and asset allocation details.')}</p>
            </div>

            <!-- Embedded In-Site SID PDF Viewer (100% On WisBees) -->
            ${localSid ? `
              <div class="wb-widget-white-card" id="wb-nfo-sid-reader">
                <div style="display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 10px; margin-bottom: 14px;">
                  <div>
                    <h3 class="wb-widget-title" style="margin: 0;">Scheme Information Document (SID)</h3>
                    <div style="font-size: 12px; color: #64748b; margin-top: 2px;">Official SID hosted on WisBees — read or download directly without leaving the page.</div>
                  </div>
                  <div style="display: flex; gap: 8px;">
                    <button class="wb-btn-download-outline wb-open-sid-modal-btn" data-sid-nfo="${esc(nfo.scheme_id || nfo.slug)}">Expand Viewer</button>
                    <a href="${esc(localSid)}" download="${esc(nfo.slug || ('nfo-' + nfo.scheme_id))}.pdf" class="wb-btn-apply-green">Download PDF &darr;</a>
                  </div>
                </div>
                <div class="wb-pdf-frame-wrap">
                  <iframe class="wb-pdf-iframe" src="${esc(localSid)}#view=FitH" title="${esc(nfo.name)} SID PDF"></iframe>
                </div>
              </div>
            ` : ''}
          </div>

          <div class="wb-dossier-right-col">
            <!-- Get Notified -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title">Get notified</h3>
              <p style="font-size: 13px; color: #64748b; margin: 0 0 14px 0; line-height: 1.45;">
                ${reminded
      ? `Reminder active for ${esc(nfo.name)}. Closing on ${esc(nfo.closure_date || 'TBA')}.`
      : 'Set a reminder to track NFO closure and allotment dates right in your WisBees dashboard.'}
              </p>
              <button class="wb-btn-orange-remind-full" data-remind-nfo="${esc(nfo.scheme_id || nfo.slug)}">
                ${bellSvg(16)}
                ${reminded ? 'Reminder Set ✓' : 'Remind me'}
              </button>
              ${localSid ? `
                <button class="wb-btn-apply-green wb-open-sid-modal-btn" data-sid-nfo="${esc(nfo.scheme_id || nfo.slug)}" style="display: block; text-align: center; width: 100%; box-sizing: border-box; padding: 10px;">
                  Read Full SID PDF
                </button>
              ` : ''}
            </div>

            <!-- Forum Discussions & Poll -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title" style="margin-bottom: 12px;">Forum discussion &amp; poll</h3>
              ${nfo.topic_url ? `
                <div style="padding-bottom: 10px; margin-bottom: 10px; border-bottom: 1px solid #f1f5f9;">
                  <a href="${esc(nfo.topic_url)}" class="wb-company-btn-link" style="display: block; margin-bottom: 4px; text-decoration: none;">
                    ${esc(topicStat ? topicStat.title : `${nfo.name} — NFO Review & Investor Poll`)}
                  </a>
                  <div style="font-size: 12px; color: #64748b;">
                    ${topicStat ? `${topicStat.replies} replies &middot; ${topicStat.views} views` : 'Vote in the WisBees community poll &rarr;'}
                  </div>
                </div>
              ` : ''}
              <a href="${esc(nfo.topic_url || '/tag/nfo')}" class="wb-btn-outline-pill" style="display: block; text-align: center; text-decoration: none;">
                ${nfo.topic_url ? 'Join NFO Discussion &amp; Poll &rarr;' : 'Browse All NFO Topics &rarr;'}
              </a>
            </div>

            <!-- Other Open NFOs Quick Switcher -->
            ${otherOpenNfos.length ? `
              <div class="wb-widget-white-card">
                <h3 class="wb-widget-title" style="margin-bottom: 8px;">Other open NFOs</h3>
                <div>
                  ${otherOpenNfos.map(o => `
                    <div class="wb-reminder-row">
                      <button class="wb-company-btn-link wb-nfo-btn-link" data-nfo="${esc(o.scheme_id || o.slug)}" style="font-size: 12.8px;">
                        ${esc(o.name)}
                      </button>
                      <span style="font-size: 11px; color: #64748b; white-space: nowrap;">${esc(formatShortDate(o.closure_date))}</span>
                    </div>
                  `).join('')}
                </div>
              </div>
            ` : ''}
          </div>
        </div>

        ${renderFooterHtml()}
      </div>
    `;
}

// --------------------------------------------------------------------------
// FOOTER RENDERER
// --------------------------------------------------------------------------
function renderFooterHtml() {
  return `
      <footer class="wb-dash-footer">
        <div>&copy; 2026 WisBees. Investments are subject to market risks. Read all offer documents carefully.</div>
        <div class="wb-footer-links">
          <a href="/about">About</a> &middot;
          <a href="/c/general-wisbees/4">Support</a> &middot;
          <a href="/privacy">Privacy</a>
        </div>
      </footer>
    `;
}

// --------------------------------------------------------------------------
// RENDER TABLE ROWS HELPERS
// --------------------------------------------------------------------------
function renderOpenIpoTable(list) {
  if (!list.length) {
    return `
        <div class="wb-empty-state-box">
          ${emptyBeeSvg}
          <h4 class="wb-empty-title">No IPOs match your current filter</h4>
          <p class="wb-empty-desc">Set a reminder or switch segment to view open public issues.</p>
          <button class="wb-btn-orange-pill wb-subnav-btn" data-tab="upcoming">Explore upcoming IPOs</button>
        </div>
      `;
  }
  return `
      <div class="wb-dash-table-wrap">
        <table class="wb-dash-table">
          <thead>
            <tr>
              <th>Company</th>
              <th style="white-space: nowrap;">Offer price</th>
              <th style="white-space: nowrap;">Open &mdash; close</th>
              <th style="white-space: nowrap;">Issue size</th>
              <th></th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            ${list.map(iss => {
    const notice = computeStatusNotice(iss);
    const subTxt = (iss.subscription_total !== null && iss.subscription_total !== undefined && Number(iss.subscription_total) > 0)
      ? ` · ${Number(iss.subscription_total).toFixed(2)}x`
      : '';
    const dateRange = `${formatShortDate(iss.open)} \u2014 ${formatShortDate(iss.close)}`;
    const isPre = /pre-apply|opens in/i.test(notice);
    const reminded = isReminded(iss.slug || iss.name);
    const bseUrl = iss.bse_url || 'https://www.bseindia.com/markets/publicissues/ipoissues?id=1&Type=P';
    return `
                <tr>
                  <td>
                    <div class="wb-company-info-flex">
                      ${renderAvatarHtml(iss.name, iss.logo_url, false)}
                      <div>
                        <button class="wb-company-btn-link" data-slug="${esc(iss.slug)}">${esc(iss.name)}</button>
                        <div class="wb-tags-row">
                          <span class="${String(iss.type).toLowerCase() === 'sme' ? 'wb-pill-badge-sme' : 'wb-pill-badge-main'}">${esc(iss.type || 'Mainboard')}</span>
                          ${iss.symbol ? `<span class="wb-pill-badge-sub">${esc(iss.symbol)}</span>` : (iss.issue_type ? `<span class="wb-pill-badge-sub">${esc(iss.issue_type)}</span>` : '')}
                        </div>
                      </div>
                    </div>
                  </td>
                  <td style="white-space: nowrap;"><strong>${esc(iss.price || iss.issue_price || 'TBA')}</strong></td>
                  <td style="white-space: nowrap;">
                    <div>${esc(dateRange)}</div>
                    <div style="font-size: 11.5px; color: ${isPre ? '#ea580c' : '#16a34a'}; font-weight: 600;">${esc(notice + subTxt)}</div>
                  </td>
                  <td style="white-space: nowrap;">${esc(iss.issue_size || iss.size || 'TBA')}</td>
                  <td style="white-space: nowrap;">
                    <button class="wb-btn-bell-outline ${reminded ? 'active' : ''}" title="Set Reminder" data-remind-slug="${esc(iss.slug)}">
                      ${bellSvg(14)}
                    </button>
                  </td>
                  <td style="white-space: nowrap;">
                    <a href="${esc(bseUrl)}" target="_blank" rel="noopener" class="wb-btn-apply-green">Apply BSE</a>
                  </td>
                </tr>
              `;
  }).join('')}
          </tbody>
        </table>
      </div>
    `;
}

function renderUpcomingIpoTable(list) {
  if (!list.length) {
    return `
        <div class="wb-empty-state-box">
          ${emptyBeeSvg}
          <h4 class="wb-empty-title">No upcoming IPOs found</h4>
          <p class="wb-empty-desc">New DRHP and RHP filings will show up here as soon as they are announced.</p>
          <button class="wb-btn-outline-pill wb-subnav-btn" data-tab="closed">Browse closed IPOs</button>
        </div>
      `;
  }
  return `
      <div class="wb-dash-table-wrap">
        <table class="wb-dash-table">
          <thead>
            <tr>
              <th>Company</th>
              <th style="white-space: nowrap;">Type</th>
              <th style="white-space: nowrap;">Opening date</th>
              <th style="white-space: nowrap;">Offer doc</th>
              <th style="white-space: nowrap;">Reminder</th>
            </tr>
          </thead>
          <tbody>
            ${list.map(iss => {
    const sebi = iss.sebi || {};
    const docHref = sebi.full_pdf_url || iss.doc || sebi.filing_url || '';
    const isSme = String(iss.type || '').toLowerCase() === 'sme';
    const reminded = isReminded(iss.slug || iss.name);
    return `
                <tr>
                  <td>
                    <div class="wb-company-info-flex">
                      ${renderAvatarHtml(iss.name, iss.logo_url, false)}
                      <div>
                        <button class="wb-company-btn-link" data-slug="${esc(iss.slug)}">${esc(iss.name)}</button>
                        ${iss.price && iss.price !== 'TBA' ? `<div style="font-size:11.5px;color:#64748b;margin-top:2px;">${esc(iss.price)}</div>` : ''}
                      </div>
                    </div>
                  </td>
                  <td style="white-space: nowrap;"><span class="${isSme ? 'wb-pill-badge-sme' : 'wb-pill-badge-main'}">${esc(iss.type || 'Mainboard')}</span></td>
                  <td style="white-space: nowrap;">${esc(iss.open || iss.date || 'To be announced')}</td>
                  <td style="white-space: nowrap;">
                    ${docHref ? `<a href="${esc(docHref)}" target="_blank" rel="noopener" style="font-size: 12.5px; font-weight: 600; color: #0f766e; text-decoration: none;">${esc(sebi.filing_type || 'DRHP')} &nearr;</a>` : `<span style="font-size:12px;color:#94a3b8;">Pending</span>`}
                  </td>
                  <td style="white-space: nowrap;">
                    <button class="wb-btn-bell-outline ${reminded ? 'active' : ''}" title="Set Reminder" data-remind-slug="${esc(iss.slug)}">
                      ${bellSvg(14)}
                    </button>
                  </td>
                </tr>
              `;
  }).join('')}
          </tbody>
        </table>
      </div>
    `;
}

function renderClosedIpoTable(list, isListedTab) {
  if (!list.length) {
    return `
        <div class="wb-empty-state-box">
          ${emptyBeeSvg}
          <h4 class="wb-empty-title">No ${isListedTab ? 'listed' : 'closed'} IPOs match your filter</h4>
          <p class="wb-empty-desc">Try clearing the search query or selecting All segments.</p>
        </div>
      `;
  }
  return `
      <div class="wb-dash-table-wrap">
        <table class="wb-dash-table">
          <thead>
            <tr>
              <th>Company</th>
              <th style="white-space: nowrap;">Type</th>
              ${isListedTab ? `
                <th style="white-space: nowrap;">Offer &rarr; List price</th>
                <th style="white-space: nowrap;">Listing date</th>
                <th style="white-space: nowrap;">Sub rate</th>
                <th style="white-space: nowrap;">Listing gain</th>
              ` : `
                <th style="white-space: nowrap;">Open</th>
                <th style="white-space: nowrap;">Close</th>
                <th style="white-space: nowrap;">Listing</th>
                <th style="white-space: nowrap;">Sub / Gain</th>
              `}
            </tr>
          </thead>
          <tbody>
            ${list.map(iss => {
    const isSme = String(iss.type || '').toLowerCase() === 'sme';
    const ret = iss.listing_return;
    const hasRet = ret !== null && ret !== undefined && !isNaN(Number(ret));
    const retHtml = hasRet
      ? `<span class="${Number(ret) >= 0 ? 'wb-pill-badge-gain' : 'wb-pill-badge-loss'}">${Number(ret) >= 0 ? '+' : ''}${Number(ret).toFixed(2)}%</span>`
      : '';
    const subHtml = (iss.subscription_total !== null && iss.subscription_total !== undefined)
      ? `<span style="font-weight: 600;">${Number(iss.subscription_total).toFixed(2)}x</span>`
      : '<span style="color:#94a3b8;">—</span>';
    return `
                <tr>
                  <td>
                    <div class="wb-company-info-flex">
                      ${renderAvatarHtml(iss.name, iss.logo_url, false)}
                      <div>
                        <button class="wb-company-btn-link" data-slug="${esc(iss.slug)}">${esc(iss.name)}</button>
                        ${iss.issue_price && iss.issue_price !== 'TBA' && !isListedTab ? `<div style="font-size:11.5px;color:#64748b;margin-top:2px;">Issue: ${esc(iss.issue_price)}</div>` : ''}
                      </div>
                    </div>
                  </td>
                  <td style="white-space: nowrap;"><span class="${isSme ? 'wb-pill-badge-sme' : 'wb-pill-badge-main'}">${esc(iss.type || 'Mainboard')}</span></td>
                  ${isListedTab ? `
                    <td style="white-space: nowrap;"><strong>${esc(iss.issue_price || iss.price || '—')}</strong> &rarr; <strong>${esc(iss.listing_price || '—')}</strong></td>
                    <td style="white-space: nowrap;">${esc(iss.listing || '—')}</td>
                    <td style="white-space: nowrap;">${subHtml}</td>
                    <td style="white-space: nowrap;">${retHtml || '<span style="color:#94a3b8;">—</span>'}</td>
                  ` : `
                    <td style="white-space: nowrap;">${esc(iss.open || '—')}</td>
                    <td style="white-space: nowrap;">${esc(iss.close || '—')}</td>
                    <td style="white-space: nowrap;">${esc(iss.listing || '—')}</td>
                    <td style="white-space: nowrap;">${retHtml || subHtml}</td>
                  `}
                </tr>
              `;
  }).join('')}
          </tbody>
        </table>
      </div>
    `;
}

function renderNfoTable(list) {
  if (!list.length) {
    return `
        <div class="wb-empty-state-box">
          ${emptyBeeSvg}
          <h4 class="wb-empty-title">No AMFI NFOs match your filter</h4>
          <p class="wb-empty-desc">Try switching between Open, Closed, or All NFOs.</p>
        </div>
      `;
  }
  return `
      <div class="wb-dash-table-wrap">
        <table class="wb-dash-table">
          <thead>
            <tr>
              <th>Scheme / AMC</th>
              <th style="white-space: nowrap;">Category</th>
              <th style="white-space: nowrap;">Offer / Min</th>
              <th style="white-space: nowrap;">Launch &mdash; close</th>
              <th style="white-space: nowrap;">SID PDF</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            ${list.map(nfo => {
    const isClosed = nfo.status === 'CLOSED';
    const mono = (nfo.amc || nfo.name || 'N').charAt(0).toUpperCase();
    return `
                <tr>
                  <td>
                    <div class="wb-company-info-flex">
                      <div class="wb-company-avatar-box">${esc(mono)}</div>
                      <div>
                        <button class="wb-company-btn-link wb-nfo-btn-link" data-nfo="${esc(nfo.scheme_id || nfo.slug)}">${esc(nfo.name)}</button>
                        <div class="wb-tags-row">
                          <span class="${isClosed ? 'wb-pill-badge-sme' : 'wb-pill-badge-main'}">${esc(nfo.status || 'OPEN')}</span>
                          <span class="wb-pill-badge-sub">${esc(nfo.amc)}</span>
                        </div>
                      </div>
                    </div>
                  </td>
                  <td>
                    <div style="font-size:12px;font-weight:600;white-space:nowrap;">${esc(nfo.scheme_type || 'NFO')}</div>
                    <div style="font-size:11px;color:#64748b;max-width:145px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;" title="${esc(nfo.scheme_category || '')}">${esc(nfo.scheme_category || '')}</div>
                  </td>
                  <td style="white-space: nowrap;">
                    <div><strong>${esc(nfo.offer_price || '₹10')}</strong></div>
                    <div style="font-size:11px;color:#64748b;max-width:115px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;" title="${esc(nfo.min_investment || '')}">${esc(nfo.min_investment || 'Refer SID')}</div>
                  </td>
                  <td style="white-space: nowrap;">
                    <div>${esc(formatShortDate(nfo.launch_date))} &mdash; ${esc(formatShortDate(nfo.closure_date))}</div>
                    <div style="font-size:11px;color:${isClosed ? '#64748b' : '#16a34a'};font-weight:600;">${isClosed ? 'Closed' : esc(computeStatusNotice(nfo))}</div>
                  </td>
                  <td style="white-space: nowrap;">
                    ${getLocalSidUrl(nfo)
        ? `<button class="wb-link-inline-btn wb-open-sid-modal-btn" data-sid-nfo="${esc(nfo.scheme_id || nfo.slug)}">Read SID</button>`
        : '<span style="color:#94a3b8;">—</span>'}
                  </td>
                  <td style="white-space: nowrap;">
                    <button class="wb-btn-apply-green wb-nfo-btn-link" data-nfo="${esc(nfo.scheme_id || nfo.slug)}">View NFO</button>
                  </td>
                </tr>
              `;
  }).join('')}
          </tbody>
        </table>
      </div>
    `;
}

function renderSebiVaultTable(list) {
  if (!list.length) {
    return `
        <div class="wb-empty-state-box">
          ${emptyBeeSvg}
          <h4 class="wb-empty-title">No SEBI filings match your filter</h4>
        </div>
      `;
  }
  const allIpos = [...(appState.data.open_ipos || []), ...(appState.data.upcoming_ipos || []), ...(appState.data.closed_ipos || [])];
  return `
      <div class="wb-dash-table-wrap">
        <table class="wb-dash-table">
          <thead>
            <tr>
              <th style="white-space: nowrap;">Date</th>
              <th>Company &amp; Document</th>
              <th style="white-space: nowrap;">Type</th>
              <th style="white-space: nowrap;">SEBI PDFs</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            ${list.map(f => {
    const key = normCompanyKey(f.company);
    const matched = key.length >= 4 ? allIpos.find(p => {
      const pk = normCompanyKey(p.name);
      return pk.length >= 4 && (pk === key || pk.includes(key) || key.includes(pk));
    }) : null;
    return `
                <tr>
                  <td style="white-space: nowrap;">${esc(f.date || '—')}</td>
                  <td>
                    <div style="font-weight: 600;">${esc(f.company)}</div>
                    <div style="font-size: 11.5px; color: #64748b;">${esc(f.title)}</div>
                  </td>
                  <td style="white-space: nowrap;"><span class="${f.filing_type === 'RHP' ? 'wb-pill-badge-main' : 'wb-pill-badge-sme'}">${esc(f.filing_type)}</span></td>
                  <td style="white-space: nowrap;">
                    <div style="display: flex; gap: 10px;">
                      ${f.full_pdf_url ? `<a href="${esc(f.full_pdf_url)}" target="_blank" rel="noopener" style="font-size: 12.5px; font-weight: 600; color: #0f766e; text-decoration: none;">Full PDF &nearr;</a>` : ''}
                      ${f.abridged_pdf_url ? `<a href="${esc(f.abridged_pdf_url)}" target="_blank" rel="noopener" style="font-size: 12.5px; font-weight: 600; color: #ea580c; text-decoration: none;">Abridged</a>` : ''}
                      ${!f.full_pdf_url && f.filing_url ? `<a href="${esc(f.filing_url)}" target="_blank" rel="noopener" style="font-size: 12.5px; font-weight: 600; color: #0f766e; text-decoration: none;">SEBI Page &nearr;</a>` : ''}
                    </div>
                  </td>
                  <td style="white-space: nowrap;">
                    ${matched ? `<button class="wb-company-btn-link" style="font-size: 12.5px;" data-slug="${esc(matched.slug)}">Dossier &rarr;</button>` : ''}
                  </td>
                </tr>
              `;
  }).join('')}
          </tbody>
        </table>
      </div>
    `;
}

// --------------------------------------------------------------------------
// RENDER MAIN DASHBOARD (LIVE DATA + EXACT WHITE / DARK THEME SPECIFICATION)
// --------------------------------------------------------------------------
function renderDashboardHtml() {
  if (appState.loading || !appState.data) {
    return `
        <div class="wb-dashboard-wrap" id="wisbees-dashboard-root">
          <div class="wb-dash-header-row">
            <div>
              <h1 class="wb-dash-title">IPOs &amp; NFOs</h1>
              <p class="wb-dash-subtitle">Fetching live issues from BSE, Groww, AMFI &amp; SEBI...</p>
            </div>
          </div>
          ${appState.loadError ? `
            <div class="wb-empty-state-box">
              ${emptyBeeSvg}
              <h4 class="wb-empty-title">${esc(appState.loadError)}</h4>
              <button class="wb-btn-orange-pill" id="wb-retry-load">Retry Live Sync</button>
            </div>
          ` : `
            <div class="wb-kpi-grid-5">
              ${[1, 2, 3, 4, 5].map(() => `<div class="wb-kpi-box"><span class="wb-kpi-label">Loading...</span><span class="wb-kpi-value">--</span></div>`).join('')}
            </div>
          `}
        </div>
      `;
  }

  const d = appState.data;
  const stats = d.stats || {};
  const seg = appState.activeSegment;
  const q = appState.searchQuery.trim().toLowerCase();

  const filterIpo = (item) => {
    if (seg === 'mainboard' && String(item.type || '').toLowerCase() !== 'mainboard') return false;
    if (seg === 'sme' && String(item.type || '').toLowerCase() !== 'sme') return false;
    if (q) {
      const hay = [item.name, item.full_name, item.symbol, item.type, item.registrar].filter(Boolean).join(' ').toLowerCase();
      if (!hay.includes(q)) return false;
    }
    return true;
  };

  const openFiltered = d.open_ipos.filter(filterIpo);
  const upcomingFiltered = d.upcoming_ipos.filter(filterIpo);
  const closedFiltered = d.closed_ipos.filter(filterIpo);
  const listedFiltered = d.listed_ipos.filter(filterIpo);

  const nfoFiltered = d.nfos.filter(nfo => {
    if (appState.nfoFilter === 'open' && nfo.status === 'CLOSED') return false;
    if (appState.nfoFilter === 'closed' && nfo.status !== 'CLOSED') return false;
    if (q) {
      const hay = [nfo.name, nfo.amc, nfo.scheme_type, nfo.scheme_category, nfo.objective].filter(Boolean).join(' ').toLowerCase();
      if (!hay.includes(q)) return false;
    }
    return true;
  });

  const sebiFiltered = d.sebi_filings.filter(f => {
    if (appState.sebiFilter !== 'all' && f.filing_type !== appState.sebiFilter) return false;
    if (q) {
      const hay = [f.company, f.title, f.filing_type, f.date].filter(Boolean).join(' ').toLowerCase();
      if (!hay.includes(q)) return false;
    }
    return true;
  });

  const isFiltered = (seg !== 'all' || q.length > 0);
  const openCount = isFiltered ? openFiltered.length : (openFiltered.length || stats.open_count || 0);
  const upcomingCount = isFiltered ? upcomingFiltered.length : (stats.upcoming_count != null ? stats.upcoming_count : upcomingFiltered.length);
  const closedCount = isFiltered ? closedFiltered.length : (stats.closed_count != null ? stats.closed_count : closedFiltered.length);

  let gainsCount, lossCount;
  if (isFiltered) {
    gainsCount = listedFiltered.filter(x => x.listing_return !== null && x.listing_return !== undefined && Number(x.listing_return) >= 0).length;
    lossCount = listedFiltered.filter(x => x.listing_return !== null && x.listing_return !== undefined && Number(x.listing_return) < 0).length;
  } else {
    gainsCount = stats.gains_count != null ? stats.gains_count : listedFiltered.filter(x => Number(x.listing_return) >= 0).length;
    lossCount = stats.loss_count != null ? stats.loss_count : listedFiltered.filter(x => Number(x.listing_return) < 0).length;
  }

  const openNfoCount = stats.open_nfo_count != null ? stats.open_nfo_count : d.nfos.filter(x => x.status !== 'CLOSED').length;
  const sebiCount = stats.sebi_filings_count != null ? stats.sebi_filings_count : d.sebi_filings.length;

  const overviewOpenNfo = (d.nfos.filter(n => n.status !== 'CLOSED' && (!q || [n.name, n.amc, n.scheme_category].join(' ').toLowerCase().includes(q)))).slice(0, 5);

  let mainColumnHtml = '';
  if (appState.activeTab === 'overview') {
    mainColumnHtml = `
        <!-- 1. Open IPOs -->
        <div class="wb-dash-section">
          <div class="wb-dash-sec-head">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">Open IPOs</h2>
              <span class="wb-sec-count-badge">${openFiltered.length}</span>
            </div>
            <a href="#" class="wb-sec-view-all wb-subnav-btn" data-tab="open">View all &rarr;</a>
          </div>
          ${renderOpenIpoTable(openFiltered)}
        </div>

        <!-- 2. Upcoming IPOs -->
        <div class="wb-dash-section">
          <div class="wb-dash-sec-head">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">Upcoming IPOs</h2>
              <span class="wb-sec-count-badge orange">${upcomingFiltered.length}</span>
            </div>
            <a href="#" class="wb-sec-view-all wb-subnav-btn" data-tab="upcoming">View all &rarr;</a>
          </div>
          ${renderUpcomingIpoTable(upcomingFiltered.slice(0, 6))}
        </div>

        <!-- 3. Closed IPOs -->
        <div class="wb-dash-section">
          <div class="wb-dash-sec-head">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">Closed IPOs</h2>
              <span class="wb-sec-count-badge">${closedCount}</span>
            </div>
            <a href="#" class="wb-sec-view-all wb-subnav-btn" data-tab="closed">View all &rarr;</a>
          </div>
          ${renderClosedIpoTable(closedFiltered.slice(0, 6), false)}
        </div>

        <!-- 4. Live Mutual Fund NFOs -->
        <div class="wb-dash-section">
          <div class="wb-dash-sec-head">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">Live NFOs</h2>
              <span class="wb-sec-count-badge">${openNfoCount} open</span>
            </div>
            <a href="#" class="wb-sec-view-all wb-subnav-btn" data-tab="nfos">View all ${d.nfos.length} &rarr;</a>
          </div>
          ${renderNfoTable(overviewOpenNfo)}
        </div>
      `;
  } else if (appState.activeTab === 'open') {
    mainColumnHtml = `
        <div class="wb-dash-section">
          <div class="wb-dash-sec-head">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">Open IPOs (BSE &amp; Groww Live)</h2>
              <span class="wb-sec-count-badge">${openFiltered.length}</span>
            </div>
          </div>
          ${renderOpenIpoTable(openFiltered)}
        </div>
      `;
  } else if (appState.activeTab === 'upcoming') {
    mainColumnHtml = `
        <div class="wb-dash-section">
          <div class="wb-dash-sec-head">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">Upcoming IPOs &amp; DRHP Pipeline</h2>
              <span class="wb-sec-count-badge orange">${upcomingFiltered.length}</span>
            </div>
          </div>
          ${renderUpcomingIpoTable(upcomingFiltered)}
        </div>
      `;
  } else if (appState.activeTab === 'closed') {
    const visibleClosed = closedFiltered.slice(0, appState.closedLimit);
    mainColumnHtml = `
        <div class="wb-dash-section">
          <div class="wb-dash-sec-head">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">Closed IPOs</h2>
              <span class="wb-sec-count-badge">${closedFiltered.length}</span>
            </div>
            <span style="font-size:12px;color:#64748b;">Showing ${visibleClosed.length} of ${closedFiltered.length}</span>
          </div>
          ${renderClosedIpoTable(visibleClosed, false)}
          ${visibleClosed.length < closedFiltered.length ? `
            <div style="margin-top: 16px; text-align: center;">
              <button class="wb-btn-outline-pill" id="wb-load-more-closed">Load +50 more (${visibleClosed.length}/${closedFiltered.length})</button>
            </div>
          ` : ''}
        </div>
      `;
  } else if (appState.activeTab === 'listed') {
    const visibleListed = listedFiltered.slice(0, appState.listedLimit);
    mainColumnHtml = `
        <div class="wb-dash-section">
          <div class="wb-dash-sec-head">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">Listed IPOs &amp; Listing Performance</h2>
              <span class="wb-sec-count-badge">${listedFiltered.length}</span>
            </div>
            <span style="font-size:12px;color:#64748b;">Showing ${visibleListed.length} of ${listedFiltered.length}</span>
          </div>
          ${renderClosedIpoTable(visibleListed, true)}
          ${visibleListed.length < listedFiltered.length ? `
            <div style="margin-top: 16px; text-align: center;">
              <button class="wb-btn-outline-pill" id="wb-load-more-listed">Load +50 more (${visibleListed.length}/${listedFiltered.length})</button>
            </div>
          ` : ''}
        </div>
      `;
  } else if (appState.activeTab === 'nfos') {
    const openNfosList = nfoFiltered.filter(x => x.status !== 'CLOSED');
    const closedNfosList = nfoFiltered.filter(x => x.status === 'CLOSED');
    const openNfosTotal = d.nfos.filter(x => x.status !== 'CLOSED').length;
    const closedNfosTotal = d.nfos.filter(x => x.status === 'CLOSED').length;
    mainColumnHtml = `
        <div class="wb-dash-section" style="margin-bottom: 14px;">
          <div class="wb-dash-sec-head" style="flex-wrap: wrap; gap: 10px; margin-bottom: 0;">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">Mutual Fund NFOs (AMFI India Live)</h2>
              <span class="wb-sec-count-badge">${nfoFiltered.length}</span>
            </div>
            <div style="display: flex; gap: 6px;">
              <button class="wb-seg-btn wb-nfo-filter-btn ${appState.nfoFilter === 'all' ? 'active' : ''}" data-nfo-filter="all" style="padding: 4px 12px; font-size: 12px;">All (${d.nfos.length})</button>
              <button class="wb-seg-btn wb-nfo-filter-btn ${appState.nfoFilter === 'open' ? 'active' : ''}" data-nfo-filter="open" style="padding: 4px 12px; font-size: 12px;">Open (${openNfosTotal})</button>
              <button class="wb-seg-btn wb-nfo-filter-btn ${appState.nfoFilter === 'closed' ? 'active' : ''}" data-nfo-filter="closed" style="padding: 4px 12px; font-size: 12px;">Closed (${closedNfosTotal})</button>
            </div>
          </div>
        </div>

        ${appState.nfoFilter !== 'closed' ? `
          <div class="wb-dash-section">
            <div class="wb-dash-sec-head">
              <div class="wb-dash-sec-title-wrap">
                <h2 class="wb-dash-sec-title">Open NFOs (AMFI Live)</h2>
                <span class="wb-sec-count-badge">${openNfosList.length}</span>
              </div>
            </div>
            ${renderNfoTable(openNfosList)}
          </div>
        ` : ''}

        ${appState.nfoFilter !== 'open' ? `
          <div class="wb-dash-section">
            <div class="wb-dash-sec-head">
              <div class="wb-dash-sec-title-wrap">
                <h2 class="wb-dash-sec-title">Closed NFOs</h2>
                <span class="wb-sec-count-badge">${closedNfosList.length}</span>
              </div>
            </div>
            ${renderNfoTable(closedNfosList)}
          </div>
        ` : ''}
      `;
  } else if (appState.activeTab === 'sebi') {
    mainColumnHtml = `
        <div class="wb-dash-section">
          <div class="wb-dash-sec-head" style="flex-wrap: wrap; gap: 10px;">
            <div class="wb-dash-sec-title-wrap">
              <h2 class="wb-dash-sec-title">SEBI Document Vault (DRHP / RHP)</h2>
              <span class="wb-sec-count-badge">${sebiFiltered.length}</span>
            </div>
            <div style="display: flex; gap: 6px; flex-wrap: wrap;">
              <button class="wb-seg-btn wb-sebi-filter-btn ${appState.sebiFilter === 'all' ? 'active' : ''}" data-sebi-filter="all" style="padding: 4px 12px; font-size: 12px;">All</button>
              <button class="wb-seg-btn wb-sebi-filter-btn ${appState.sebiFilter === 'DRHP / UDRHP' ? 'active' : ''}" data-sebi-filter="DRHP / UDRHP" style="padding: 4px 12px; font-size: 12px;">DRHP / UDRHP</button>
              <button class="wb-seg-btn wb-sebi-filter-btn ${appState.sebiFilter === 'RHP' ? 'active' : ''}" data-sebi-filter="RHP" style="padding: 4px 12px; font-size: 12px;">RHP</button>
            </div>
          </div>
          ${renderSebiVaultTable(sebiFiltered)}
        </div>
      `;
  }

  return `
      <div class="wb-dashboard-wrap" id="wisbees-dashboard-root">
        <!-- Title & Search Row -->
        <div class="wb-dash-header-row">
          <div>
            <h1 class="wb-dash-title">IPOs &amp; NFOs</h1>
            <p class="wb-dash-subtitle">Live issues from BSE, Groww and AMFI, with DRHP, RHP and SID documents.</p>
            ${d.scraped_at ? `
              <div class="wb-sync-strip">
                <span class="wb-sync-dot"></span>
                <span>Live Sync: ${esc(d.scraped_at)}</span>
              </div>
            ` : ''}
          </div>
          <div class="wb-dash-search-box">
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
              <circle cx="11" cy="11" r="8"></circle>
              <line x1="21" y1="21" x2="16.65" y2="16.65"></line>
            </svg>
            <input type="text" id="wb-dash-search-input" class="wb-dash-search-input" placeholder="Search company, NFO or AMC" value="${esc(appState.searchQuery)}">
          </div>
        </div>

        <!-- Subnav Tabs -->
        <div class="wb-dash-subnav">
          <button class="wb-subnav-btn ${appState.activeTab === 'overview' ? 'active' : ''}" data-tab="overview">Overview</button>
          <button class="wb-subnav-btn ${appState.activeTab === 'open' ? 'active' : ''}" data-tab="open">Open (${openFiltered.length})</button>
          <button class="wb-subnav-btn ${appState.activeTab === 'upcoming' ? 'active' : ''}" data-tab="upcoming">Upcoming (${upcomingFiltered.length})</button>
          <button class="wb-subnav-btn ${appState.activeTab === 'closed' ? 'active' : ''}" data-tab="closed">Closed</button>
          <button class="wb-subnav-btn ${appState.activeTab === 'listed' ? 'active' : ''}" data-tab="listed">Listed</button>
          <button class="wb-subnav-btn ${appState.activeTab === 'nfos' ? 'active' : ''}" data-tab="nfos">NFOs (${d.nfos.length})</button>
          <button class="wb-subnav-btn ${appState.activeTab === 'sebi' ? 'active' : ''}" data-tab="sebi">SEBI Vault (${sebiCount})</button>
        </div>

        <!-- Filter Segment Pills -->
        <div class="wb-segment-row">
          <button class="wb-seg-btn ${appState.activeSegment === 'all' ? 'active' : ''}" data-seg="all">All</button>
          <button class="wb-seg-btn ${appState.activeSegment === 'mainboard' ? 'active' : ''}" data-seg="mainboard">Mainboard</button>
          <button class="wb-seg-btn ${appState.activeSegment === 'sme' ? 'active' : ''}" data-seg="sme">SME</button>
        </div>

        <!-- 5 KPI Cards Row -->
        <div class="wb-kpi-grid-5">
          <div class="wb-kpi-box" style="cursor:pointer;" data-kpi-tab="open">
            <span class="wb-kpi-label">Open IPOs</span>
            <span class="wb-kpi-value">${openCount}</span>
          </div>
          <div class="wb-kpi-box" style="cursor:pointer;" data-kpi-tab="upcoming">
            <span class="wb-kpi-label">Upcoming IPOs</span>
            <span class="wb-kpi-value">${upcomingCount}</span>
          </div>
          <div class="wb-kpi-box" style="cursor:pointer;" data-kpi-tab="closed">
            <span class="wb-kpi-label">Closed IPOs</span>
            <span class="wb-kpi-value">${closedCount}</span>
          </div>
          <div class="wb-kpi-box" style="cursor:pointer;" data-kpi-tab="listed">
            <span class="wb-kpi-label">Listed in gains</span>
            <span class="wb-kpi-value green">${gainsCount}</span>
          </div>
          <div class="wb-kpi-box" style="cursor:pointer;" data-kpi-tab="listed">
            <span class="wb-kpi-label">Listed in loss</span>
            <span class="wb-kpi-value red">${lossCount}</span>
          </div>
        </div>

        <!-- Main Body: 2 Columns -->
        <div class="wb-dash-body-grid">
          <div class="wb-dash-left-col">
            ${mainColumnHtml}
          </div>

          <!-- Right Column -->
          <div class="wb-dash-right-col">
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title">How to apply for an IPO</h3>
              <div class="wb-how-step-item">
                <div class="wb-how-step-num">1</div>
                <div class="wb-how-step-text">Pick an open IPO from the list and tap <strong>Apply BSE</strong>.</div>
              </div>
              <div class="wb-how-step-item">
                <div class="wb-how-step-num">2</div>
                <div class="wb-how-step-text">Enter the lot size, price and your UPI ID.</div>
              </div>
              <div class="wb-how-step-item" style="margin-bottom: 0;">
                <div class="wb-how-step-num">3</div>
                <div class="wb-how-step-text">Approve the UPI mandate in your UPI app.</div>
              </div>
            </div>

            <!-- Your Reminders Card (Interactive) -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title">Your reminders</h3>
              ${!appState.currentUser ? `
                <p style="font-size: 13px; color: #64748b; margin: 0 0 12px; line-height: 1.45;">
                  Log in to set IPO/NFO reminders and receive email alerts on your registered email.
                </p>
                <button type="button" class="wb-btn-apply-green" id="wb-sidebar-login-btn" style="width: 100%; justify-content: center;">Log in to Set Reminders</button>
              ` : appState.reminders.length ? `
                <div>
                  ${appState.reminders.map(r => {
    const isNfoItem = String(r.kind || '').toLowerCase() === 'nfo';
    return `
                    <div class="wb-reminder-row">
                      <button class="wb-company-btn-link ${isNfoItem ? 'wb-nfo-btn-link' : ''}" ${isNfoItem ? `data-nfo="${esc(r.slug)}"` : `data-slug="${esc(r.slug)}"`} style="font-size: 13px;">
                        ${esc(r.name)}
                      </button>
                      <button class="wb-btn-bell-outline active" style="padding: 4px 6px;" title="Remove" data-remove-remind="${esc(r.slug)}">
                        &times;
                      </button>
                    </div>
                  `;
  }).join('')}
                </div>
              ` : `
                <p style="font-size: 13px; color: #64748b; margin: 0; line-height: 1.45;">
                  No reminders yet. Tap the bell on any IPO or NFO to get an email alert.
                </p>
              `}
            </div>

            <!-- Documents Card (Live Counts) -->
            <div class="wb-widget-white-card">
              <h3 class="wb-widget-title">Documents</h3>
              <a href="#" class="wb-doc-row wb-subnav-btn" data-tab="sebi">
                <span>SEBI Document Vault</span>
                <span class="wb-pill-badge-sub">${sebiCount}</span>
              </a>
              <a href="#" class="wb-doc-row wb-subnav-btn" data-tab="nfos">
                <span>Live Mutual Fund NFOs</span>
                <span class="wb-pill-badge-main">${openNfoCount} open</span>
              </a>
              <a href="/c/general-wisbees/4" class="wb-doc-row">
                <span>About IPOs &amp; guide</span>
                <span>&rarr;</span>
              </a>
            </div>
          </div>
        </div>

        ${renderFooterHtml()}
      </div>
    `;
}

// --------------------------------------------------------------------------
// THEME TOGGLE & DARK MODE CONTROLLER
// --------------------------------------------------------------------------
const LOGO_LIGHT = '/uploads/default/original/1X/8f4afe8dc48b47cefb564ab82ce3bf0b195c09b6.png';
const LOGO_DARK = '/uploads/default/original/1X/a80dde93f1872e002854c491772a877411527e2a.png';

function initThemeMode() {
  try {
    const savedMode = localStorage.getItem('wb_theme_mode');
    if (savedMode === 'dark') {
      document.body.classList.add('wb-theme-dark');
      document.documentElement.classList.add('wb-theme-dark');
    } else {
      document.body.classList.remove('wb-theme-dark');
      document.documentElement.classList.remove('wb-theme-dark');
    }
  } catch (e) { }
}
initThemeMode();

function syncSidebarHighlight() {
  try {
    const isDash = document.body.classList.contains('wb-dash-active');
    const sidebarLinks = document.querySelectorAll('.sidebar-wrapper a.sidebar-section-link');
    sidebarLinks.forEach(link => {
      link.style.backgroundColor = '';
      link.style.color = '';
      link.style.fontWeight = '';
      link.classList.remove('wb-sidebar-active');

      const txt = (link.textContent || '').trim().toLowerCase();
      if (isDash && txt.includes('all ipo')) {
        link.classList.add('wb-sidebar-active');
      } else if (txt === 'topics' && isDash) {
        link.classList.remove('active');
      }
    });
  } catch (e) { }
}

function applyThemeMode(isDark) {
  if (isDark) {
    document.body.classList.add('wb-theme-dark');
    document.documentElement.classList.add('wb-theme-dark');
    try { localStorage.setItem('wb_theme_mode', 'dark'); } catch (e) { }
  } else {
    document.body.classList.remove('wb-theme-dark');
    document.documentElement.classList.remove('wb-theme-dark');
    try { localStorage.setItem('wb_theme_mode', 'light'); } catch (e) { }
  }
  syncLogo();
  updateToggleBtn();
  syncSidebarHighlight();
}

function syncLogo() {
  const isDark = document.body.classList.contains('wb-theme-dark');
  const targetSrc = isDark ? LOGO_DARK : LOGO_LIGHT;
  const logos = document.querySelectorAll('.d-header #site-logo, .d-header .logo-big, .d-header .logo-small, .d-header .logo-mobile');
  logos.forEach(img => {
    const cur = img.getAttribute('src') || '';
    if (cur !== targetSrc && !cur.endsWith(targetSrc)) {
      img.src = targetSrc;
    }
  });
}

function ensureThemeToggle() {
  const panel = document.querySelector('.d-header .panel');
  if (!panel) return;

  let wrap = document.getElementById('wb-theme-toggle-wrap');
  if (!wrap || !panel.contains(wrap)) {
    if (wrap) wrap.remove();
    wrap = document.createElement('li');
    wrap.id = 'wb-theme-toggle-wrap';
    wrap.className = 'header-dropdown-toggle wb-theme-toggle-wrap';
    wrap.innerHTML = `<button id="wb-theme-toggle" class="wb-theme-toggle-btn" type="button" aria-label="Toggle Dark / Light Mode" title="Toggle Theme"></button>`;

    const icons = panel.querySelector('.icons.d-header-icons');
    if (icons) {
      icons.insertBefore(wrap, icons.firstChild);
    } else {
      panel.appendChild(wrap);
    }

    const btn = wrap.querySelector('#wb-theme-toggle');
    if (btn) {
      btn.onclick = function (e) {
        e.preventDefault();
        e.stopPropagation();
        applyThemeMode(!document.body.classList.contains('wb-theme-dark'));
      };
    }
  }

  updateToggleBtn();
  syncLogo();
}

function ensureProfilePasswordCard() {
  const path = window.location.pathname || '';
  if (!path.includes('/preferences/account')) return;
  const prefsForm = document.querySelector('.user-preferences .form-vertical, .user-preferences form');
  if (!prefsForm || document.getElementById('wb-profile-password-card')) return;

  const secPath = path.replace('/preferences/account', '/preferences/security');
  const card = document.createElement('div');
  card.id = 'wb-profile-password-card';
  card.className = 'wb-profile-password-card';
  card.innerHTML = `
    <div class="wb-profile-password-info">
      <h4>Password &amp; Security</h4>
      <p>Set or change your account password via email verification or manage two-factor security.</p>
    </div>
    <div class="wb-profile-password-actions">
      <button type="button" class="wb-btn-apply-green" id="wb-send-pw-reset-btn">Change / Set Password</button>
      <a href="${esc(secPath)}" class="wb-btn-download-outline">Security Settings &rarr;</a>
    </div>
  `;

  const saveControls = prefsForm.querySelector('.controls.save-button, .save-button, .save-controls');
  if (saveControls) {
    prefsForm.insertBefore(card, saveControls);
  } else {
    prefsForm.appendChild(card);
  }

  const resetBtn = card.querySelector('#wb-send-pw-reset-btn');
  if (resetBtn) {
    resetBtn.onclick = async function (e) {
      e.preventDefault();
      if (!appState.currentUser) await refreshUserAndReminders(false);
      const loginId = (appState.currentUser && (appState.currentUser.email || appState.currentUser.username)) || '';
      if (!loginId) {
        window.location.href = secPath;
        return;
      }
      resetBtn.disabled = true;
      resetBtn.textContent = 'Sending email...';
      try {
        const csrf = await ensureCsrfToken();
        const res = await fetch('/session/forgot_password', {
          method: 'POST',
          credentials: 'same-origin',
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'X-CSRF-Token': csrf
          },
          body: JSON.stringify({ login: loginId })
        });
        if (res.ok) {
          showToast(`Password change link sent to ${loginId}! Check your inbox.`, 'success');
        } else {
          showToast('Opening Security Settings to update password.', 'error');
          window.location.href = secPath;
        }
      } catch (err) {
        window.location.href = secPath;
      } finally {
        resetBtn.disabled = false;
        resetBtn.textContent = 'Change / Set Password';
      }
    };
  }
}

window.applyThemeMode = applyThemeMode;
window.syncLogo = syncLogo;
window.ensureThemeToggle = ensureThemeToggle;
window.toggleThemeMode = function () {
  applyThemeMode(!document.body.classList.contains('wb-theme-dark'));
};

function updateToggleBtn() {
  const btn = document.getElementById('wb-theme-toggle');
  if (!btn) return;
  const isDark = document.body.classList.contains('wb-theme-dark');
  if (isDark) {
    btn.innerHTML = `
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="#facc15" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
          <circle cx="12" cy="12" r="5"></circle>
          <line x1="12" y1="1" x2="12" y2="3"></line>
          <line x1="12" y1="21" x2="12" y2="23"></line>
          <line x1="4.22" y1="4.22" x2="5.64" y2="5.64"></line>
          <line x1="18.36" y1="18.36" x2="19.78" y2="19.78"></line>
          <line x1="1" y1="12" x2="3" y2="12"></line>
          <line x1="21" y1="12" x2="23" y2="12"></line>
          <line x1="4.22" y1="19.78" x2="5.64" y2="18.36"></line>
          <line x1="18.36" y1="5.64" x2="19.78" y2="4.22"></line>
        </svg>
      `;
    btn.setAttribute('title', 'Switch to Light Mode');
  } else {
    btn.innerHTML = `
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="#475569" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
          <path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"></path>
        </svg>
      `;
    btn.setAttribute('title', 'Switch to Dark Mode');
  }
}

// --------------------------------------------------------------------------
// MOUNTING & EVENT WIRING
// --------------------------------------------------------------------------
function ensureMounted() {
  ensureThemeToggle();
  ensureProfilePasswordCard();
  const path = window.location.pathname;
  const isDashboardRoute = (path === '/' || path === '/c/ipo-nfo/5' || path.startsWith('/c/ipo-nfo'));
  const outlet = document.querySelector('#main-outlet');
  if (!outlet) return;

  let mountPoint = document.getElementById('wisbees-root-container');

  if (isDashboardRoute) {
    document.body.classList.add('wb-dash-active');

    if (!mountPoint || !outlet.contains(mountPoint)) {
      if (!mountPoint) {
        mountPoint = document.createElement('div');
        mountPoint.id = 'wisbees-root-container';
      }
      outlet.prepend(mountPoint);
    }

    mountPoint.style.display = 'block';

    syncSidebarHighlight();

    if (appState.activeNfoSlug) {
      if (!mountPoint.querySelector('#wb-nfo-dossier--' + appState.activeNfoSlug)) {
        mountPoint.innerHTML = renderNfoDossierHtml(appState.activeNfoSlug);
        attachEventListeners();
      }
    } else if (appState.activeDossierSlug) {
      if (!mountPoint.querySelector('.wb-dossier-wrap') || mountPoint.querySelector('.wb-dossier-wrap').id !== 'wb-dossier--' + appState.activeDossierSlug) {
        mountPoint.innerHTML = renderDossierHtml(appState.activeDossierSlug);
        attachEventListeners();
      }
    } else {
      if (!mountPoint.querySelector('#wisbees-dashboard-root')) {
        mountPoint.innerHTML = renderDashboardHtml();
        attachEventListeners();
      }
    }
  } else {
    appState.activeDossierSlug = null;
    appState.activeNfoSlug = null;
    document.body.classList.remove('wb-dash-active');
    if (mountPoint && mountPoint.style.display !== 'none') {
      mountPoint.style.display = 'none';
    }

    try {
      const bannerInp = document.querySelector('.welcome-banner input.search-term__input');
      if (bannerInp && bannerInp.placeholder !== 'Search IPO news, NFOs and discussions') {
        bannerInp.placeholder = 'Search IPO news, NFOs and discussions';
      }

      let forumFooter = document.getElementById('wb-forum-footer');
      if (!forumFooter) {
        forumFooter = document.createElement('div');
        forumFooter.id = 'wb-forum-footer';
        forumFooter.innerHTML = renderFooterHtml();
        outlet.appendChild(forumFooter);
      }
    } catch (e) { }
  }
}

function attachEventListeners() {
  const root = document.getElementById('wisbees-root-container');
  if (!root) return;

  // Retry fetch button
  const retryBtn = root.querySelector('#wb-retry-load');
  if (retryBtn) {
    retryBtn.onclick = function () {
      appState.loading = true;
      appState.loadError = null;
      rerenderCurrentView();
      fetchLiveDashboardData();
    };
  }

  // Company link clicks -> Open IPO Dossier
  root.querySelectorAll('.wb-company-btn-link[data-slug]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const slug = this.getAttribute('data-slug');
      if (slug) {
        appState.activeDossierSlug = slug;
        appState.activeNfoSlug = null;
        appState.activeFinTab = null;
        appState.activeSrTab = 'strengths';
        rerenderCurrentView();
        window.scrollTo({ top: 0, behavior: 'smooth' });
      }
    };
  });

  // NFO link clicks -> Open NFO Dossier
  root.querySelectorAll('.wb-nfo-btn-link[data-nfo]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const nfoId = this.getAttribute('data-nfo');
      if (nfoId) {
        appState.activeNfoSlug = nfoId;
        appState.activeDossierSlug = null;
        updateUrlState({ nfo: nfoId });
        rerenderCurrentView();
        window.scrollTo({ top: 0, behavior: 'smooth' });
      }
    };
  });

  // Open In-App SID PDF Viewer Modal (never leaves WisBees)
  root.querySelectorAll('.wb-open-sid-modal-btn[data-sid-nfo]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const nfoId = this.getAttribute('data-sid-nfo');
      const nfo = findNfoByKey(nfoId);
      if (nfo) {
        const url = getLocalSidUrl(nfo);
        if (url) {
          appState.activePdfModal = {
            title: nfo.name,
            url: url,
            filename: `${nfo.slug || ('nfo-' + nfo.scheme_id)}.pdf`,
            nfoKey: nfo.scheme_id || nfo.slug
          };
          syncPdfModalDom();
        }
      }
    };
  });

  // Breadcrumb Go Home
  root.querySelectorAll('[data-action="go-home"]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      appState.activeDossierSlug = null;
      appState.activeNfoSlug = null;
      appState.activeTab = 'overview';
      updateUrlState({});
      rerenderCurrentView();
      window.scrollTo({ top: 0, behavior: 'smooth' });
    };
  });

  // Subnav tab clicks & View All links & KPI card shortcuts
  root.querySelectorAll('.wb-subnav-btn, .wb-sec-view-all, [data-kpi-tab]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const tab = this.getAttribute('data-tab') || this.getAttribute('data-kpi-tab');
      if (tab) {
        appState.activeTab = tab;
        appState.activeDossierSlug = null;
        appState.activeNfoSlug = null;
        updateUrlState({ tab: tab });
        rerenderCurrentView();
        window.scrollTo({ top: 0, behavior: 'smooth' });
      }
    };
  });

  // Segment filter clicks (All, Mainboard, SME)
  root.querySelectorAll('.wb-seg-btn[data-seg]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const seg = this.getAttribute('data-seg');
      if (seg) {
        appState.activeSegment = seg;
        rerenderCurrentView();
      }
    };
  });

  // NFO filter pills (All / Open / Closed)
  root.querySelectorAll('.wb-nfo-filter-btn[data-nfo-filter]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      appState.nfoFilter = this.getAttribute('data-nfo-filter') || 'all';
      rerenderCurrentView();
    };
  });

  // SEBI filter pills
  root.querySelectorAll('.wb-sebi-filter-btn[data-sebi-filter]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      appState.sebiFilter = this.getAttribute('data-sebi-filter') || 'all';
      rerenderCurrentView();
    };
  });

  // Pagination Load More buttons
  const moreClosedBtn = root.querySelector('#wb-load-more-closed');
  if (moreClosedBtn) {
    moreClosedBtn.onclick = function () {
      appState.closedLimit += 50;
      rerenderCurrentView();
    };
  }

  const moreListedBtn = root.querySelector('#wb-load-more-listed');
  if (moreListedBtn) {
    moreListedBtn.onclick = function () {
      appState.listedLimit += 50;
      rerenderCurrentView();
    };
  }

  // Financials tabs (Revenue, Total Assets, Profit, EBITDA)
  root.querySelectorAll('.wb-fin-tab-btn').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const finMetric = this.getAttribute('data-fin');
      if (finMetric) {
        appState.activeFinTab = finMetric;
        root.querySelectorAll('.wb-fin-tab-btn').forEach(b => b.classList.remove('active'));
        this.classList.add('active');
        const chartContainer = root.querySelector('.wb-barchart-container');
        const slug = chartContainer ? chartContainer.getAttribute('data-slug') : appState.activeDossierSlug;
        const ipo = findIpoBySlug(slug);
        if (chartContainer && ipo) {
          chartContainer.innerHTML = renderFinChartHtml(ipo.financials || [], finMetric);
        }
      }
    };
  });

  // Strengths & Risks tabs
  root.querySelectorAll('.wb-sr-tab-btn').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const srType = this.getAttribute('data-sr');
      if (srType) {
        appState.activeSrTab = srType;
        rerenderCurrentView();
      }
    };
  });

  // Live search input
  const searchInput = root.querySelector('#wb-dash-search-input');
  if (searchInput) {
    searchInput.oninput = function () {
      appState.searchQuery = this.value;
      rerenderCurrentView();
      const newInp = document.getElementById('wb-dash-search-input');
      if (newInp) {
        newInp.focus();
        newInp.selectionStart = newInp.selectionEnd = newInp.value.length;
      }
    };
  }

  // Sidebar login CTA inside Your Reminders widget
  const sidebarLoginBtn = root.querySelector('#wb-sidebar-login-btn');
  if (sidebarLoginBtn) {
    sidebarLoginBtn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      triggerDiscourseLogin(false);
    };
  }

  // IPO Reminder Bells
  root.querySelectorAll('[data-remind-slug]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const slug = this.getAttribute('data-remind-slug');
      const ipo = findIpoBySlug(slug);
      if (ipo) handleReminderAction(ipo);
    };
  });

  // NFO Reminder Bells
  root.querySelectorAll('[data-remind-nfo]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const id = this.getAttribute('data-remind-nfo');
      const nfo = findNfoByKey(id);
      if (nfo) handleReminderAction(nfo);
    };
  });

  // Remove reminder shortcut
  root.querySelectorAll('[data-remove-remind]').forEach(btn => {
    btn.onclick = function (e) {
      e.preventDefault();
      e.stopPropagation();
      const slug = this.getAttribute('data-remove-remind');
      const existing = appState.reminders.find(r => String(r.slug) === String(slug));
      if (existing) handleReminderAction(existing);
    };
  });
}

// Kick off live fetch + user reminder sync + auto-refresh every 5 minutes + Discourse mount loop
refreshUserAndReminders(true);
fetchLiveDashboardData();
setInterval(fetchLiveDashboardData, 5 * 60 * 1000);
setInterval(ensureMounted, 250);
window.addEventListener('DOMContentLoaded', ensureMounted);
window.addEventListener('popstate', ensureMounted);
}) ();
</script >
