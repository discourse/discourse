/* eslint-disable ember/no-jquery */
import { ASYNC_OBSERVERS, SYNC_OBSERVERS } from "@ember/-internals/metal";
import * as runloop from "@ember/runloop";
import $ from "jquery";
import config from "discourse/config/environment";
import EmbedMode from "discourse/lib/embed-mode";
import { setDefaultOwner } from "discourse/lib/get-owner";
import { setupS3CDN } from "discourse/lib/get-url";
import PreloadStore, {
  populatePreloadStore,
} from "discourse/lib/preload-store";
import { setURLContainer } from "discourse/lib/url";
import { WebauthnAbortHandler } from "discourse/lib/webauthn";
import { expireModuleTrieCache } from "discourse/resolver";
import { resetAppState } from "discourse/static/testing/reset-app-state";
import I18n from "discourse-i18n";

const TRACKED_TARGETS = () => [
  window,
  document,
  document.documentElement,
  document.body,
];

function isTrackedTarget(target) {
  return (
    target === window ||
    target === document ||
    target === document.documentElement ||
    target === document.body
  );
}

function listenerCapture(options) {
  if (typeof options === "boolean") {
    return options;
  }
  return Boolean(options && options.capture);
}

function stylesheetSignature(el) {
  if (el.tagName === "STYLE") {
    return [
      "STYLE",
      el.id || "",
      el.getAttribute("media") || "",
      el.className || "",
      el.dataset.previewComponentId || "",
      el.textContent || "",
    ].join("|");
  }
  return [
    el.getAttribute("href") || "",
    el.getAttribute("media") || "",
    el.className || "",
    el.dataset.schemeId || "",
    el.dataset.target || "",
  ].join("|");
}

const STAFF_EXTRA_LOCALE_PATTERN =
  /\/extra-locales\/[^/]+\/[^/]+\/(admin|wizard)\.js(\?|$)/;

const SYNCED_HEAD_SINGLE_SELECTORS = [
  'meta[name="csrf-token"]',
  'meta[name="csrf-param"]',
  'meta[name="description"]',
  'meta[name="robots"]',
  'meta[name="color-scheme"]',
  'meta[name="google-site-verification"]',
  'meta[name="discourse_theme_id"]',
  'meta[name="discourse_theme_preview"]',
  'meta[name="discourse_current_homepage"]',
  'meta[name="discourse-track-view-session-id"]',
  "meta#discourse-error",
  'meta[name="fragment"]',
  'meta[name="shared_session_key"]',
  'meta[name="apple-itunes-app"]',
  "meta#data-discourse-setup",
  'meta[name="discourse/config/environment"]',
  "meta#data-authentication",
  'link[rel="canonical"]',
  'link[rel="icon"]',
  'link[rel="apple-touch-icon"]',
  'link[rel="search"]',
  "link#manifest-link",
];

const SYNCED_HEAD_MULTI_SELECTORS = [
  'meta[name="theme-color"]',
  'meta[property^="og:"]',
  'meta[property^="article:"]',
  'meta[name^="twitter:"]',
  'link[rel="alternate"]',
  'link[rel="prev"]',
  'link[rel="next"]',
];

const MANAGED_HEAD_SELECTOR = [
  ...SYNCED_HEAD_SINGLE_SELECTORS,
  ...SYNCED_HEAD_MULTI_SELECTORS,
  "meta[charset]",
  'meta[name="generator"]',
  'meta[name="viewport"]',
  'meta[name="discourse-base-uri"]',
  'link[rel="preload"]',
  'link[rel="modulepreload"]',
  'link[rel="stylesheet"]',
  'link[rel="manifest"]',
].join(", ");

function isManagedHeadElement(el) {
  if (el.tagName === "TITLE" || el.tagName === "SCRIPT") {
    return true;
  }
  if (el.tagName === "STYLE" && el.dataset.rolldownModuleId) {
    return true;
  }
  if (el.tagName === "META" || el.tagName === "LINK") {
    return el.matches(MANAGED_HEAD_SELECTOR);
  }
  return false;
}

function isStaffExtraLocaleScript(src) {
  return Boolean(src && STAFF_EXTRA_LOCALE_PATTERN.test(src));
}

function computeRuntimeKey(doc, cspKey) {
  const scripts = [...doc.querySelectorAll("script[src]")]
    .filter((s) => !isStaffExtraLocaleScript(s.getAttribute("src")))
    .map(
      (s) =>
        `${s.type || ""}|${s.defer ? "d" : ""}|${s.async ? "a" : ""}|${s.getAttribute("src")}`
    );

  const allModulepreloadLinks = [
    ...doc.querySelectorAll(
      'link[rel="modulepreload"][data-theme-id], link[rel="modulepreload"][data-plugin-name]'
    ),
  ];

  const activePluginNames = new Set();
  const adminTaggedPluginNames = new Set();
  const modulepreloads = allModulepreloadLinks
    .filter((l) => {
      if (l.dataset.pluginAdmin === "true") {
        if (l.dataset.pluginName) {
          adminTaggedPluginNames.add(l.dataset.pluginName);
        }
        return false;
      }
      if (l.dataset.pluginName) {
        activePluginNames.add(l.dataset.pluginName);
      }
      return true;
    })
    .map(
      (l) =>
        `${l.getAttribute("href") || ""}|${l.dataset.themeId || ""}|${l.dataset.pluginName || ""}`
    );

  const ignoredImportmapPlugins = new Set(
    [...adminTaggedPluginNames].filter((name) => !activePluginNames.has(name))
  );

  const importmaps = [...doc.querySelectorAll('script[type="importmap"]')].map(
    (s) => {
      const raw = s.textContent.trim();
      try {
        const parsed = JSON.parse(raw);
        if (parsed && typeof parsed.imports === "object" && parsed.imports) {
          for (const pluginName of ignoredImportmapPlugins) {
            const key = `discourse/plugins/${pluginName}`;
            if (key in parsed.imports && !(`${key}?` in parsed.imports)) {
              delete parsed.imports[key];
            }
          }
          return JSON.stringify(parsed);
        }
      } catch {}
      return raw;
    }
  );

  const inlineScripts = [...doc.querySelectorAll("script:not([src])")]
    .filter(
      (s) =>
        s.id !== "data-preloaded" &&
        s.type !== "importmap" &&
        s.type !== "application/json" &&
        s.type !== "application/ld+json"
    )
    .map((s) => `${s.id || ""}|${s.type || ""}|${s.textContent.trim()}`);

  const customHeadHtml = [...doc.head.children]
    .filter((el) => !isManagedHeadElement(el))
    .map((el) => el.outerHTML);

  const customBodyHtml = [...doc.body.children]
    .filter(
      (el) =>
        el.tagName !== "DISCOURSE-ASSETS" &&
        el.tagName !== "NOSCRIPT" &&
        el.tagName !== "SCRIPT" &&
        el.id !== "main" &&
        el.id !== "hidden-login-form" &&
        el.id !== "d-splash"
    )
    .map((el) => el.outerHTML);

  const setupDataset =
    doc.getElementById("data-discourse-setup")?.dataset || {};

  return {
    scripts,
    modulepreloads,
    importmaps,
    inlineScripts,
    customHeadHtml,
    customBodyHtml,
    themeId:
      doc.querySelector('meta[name="discourse_theme_id"]')?.content || "",
    themePreview:
      doc.querySelector('meta[name="discourse_theme_preview"]')?.content || "",
    baseUri: setupDataset.baseUri || "",
    safeMode: setupDataset.safeMode || "",
    csp: cspKey || "",
  };
}

function diffRuntimeKeys(expected, actual) {
  for (const field of Object.keys(expected)) {
    if (JSON.stringify(expected[field]) !== JSON.stringify(actual[field])) {
      return field;
    }
  }
  return null;
}

function syncElementBySelector(parent, fetchedDoc, selector) {
  const existing = [...parent.querySelectorAll(selector)];
  const incoming = [...fetchedDoc.querySelectorAll(selector)];

  for (const el of existing) {
    el.remove();
  }

  for (const el of incoming) {
    parent.appendChild(document.importNode(el, true));
  }
}

function syncSingleElement(parent, fetchedDoc, selector) {
  const existing = parent.querySelector(selector);
  const incoming = fetchedDoc.querySelector(selector);

  if (!incoming) {
    existing?.remove();
    return null;
  }

  const imported = document.importNode(incoming, true);
  if (existing) {
    existing.replaceWith(imported);
  } else {
    parent.appendChild(imported);
  }
  return imported;
}

function syncConfigModule(configMeta) {
  const raw = configMeta?.getAttribute("content");
  if (!raw) {
    return null;
  }

  const parsed = JSON.parse(decodeURIComponent(raw));
  for (const key of Object.keys(config)) {
    if (!(key in parsed)) {
      delete config[key];
    }
  }
  Object.assign(config, parsed);
  return parsed;
}

async function syncStylesheets(fetchedDoc, origSetTimeout) {
  const currentContainer = document.querySelector(
    "discourse-assets-stylesheets"
  );
  const incomingContainer = fetchedDoc.querySelector(
    "discourse-assets-stylesheets"
  );

  if (!currentContainer || !incomingContainer) {
    return;
  }

  const currentNodes = [
    ...currentContainer.querySelectorAll('link[rel="stylesheet"], style'),
  ];
  const incomingNodes = [
    ...incomingContainer.querySelectorAll('link[rel="stylesheet"], style'),
  ];

  const currentSigs = currentNodes.map(stylesheetSignature);
  const incomingSigs = incomingNodes.map(stylesheetSignature);

  if (
    currentSigs.length === incomingSigs.length &&
    currentSigs.every((sig, idx) => sig === incomingSigs[idx])
  ) {
    return;
  }

  const loadedHrefs = new Set(
    currentNodes
      .filter((el) => el.tagName === "LINK")
      .map((link) => link.getAttribute("href"))
      .filter(Boolean)
  );
  const loadPromises = [];
  const fragment = document.createDocumentFragment();

  for (const incomingEl of incomingNodes) {
    if (incomingEl.tagName === "STYLE") {
      fragment.appendChild(document.importNode(incomingEl, true));
      continue;
    }

    const link = document.createElement("link");
    for (const attr of incomingEl.attributes) {
      link.setAttribute(attr.name, attr.value);
    }

    const href = link.getAttribute("href");
    if (href && !loadedHrefs.has(href)) {
      loadPromises.push(
        new Promise((resolve) => {
          const timer = origSetTimeout(resolve, 5000);
          const done = () => {
            clearTimeout(timer);
            resolve();
          };
          link.addEventListener("load", done, { once: true });
          link.addEventListener("error", done, { once: true });
        })
      );
    }

    fragment.appendChild(link);
  }

  currentContainer.replaceChildren(fragment);

  if (loadPromises.length > 0) {
    await Promise.all(loadPromises);
  }
}

function resetMessageBus() {
  const mb = window.MessageBus;
  if (!mb) {
    return;
  }

  try {
    mb.stop();
  } catch {}

  try {
    mb.longPoll?.abort?.();
  } catch {}

  try {
    mb.unsubscribe("*");
  } catch {}

  if (Array.isArray(mb.callbacks)) {
    mb.callbacks.length = 0;
  }

  mb.headers = {};
  mb.failCount = 0;
  mb.clientId = crypto.randomUUID().replace(/-/g, "");

  if (mb.paused) {
    try {
      mb.resume();
      mb.stop();
    } catch {}
  }
}

export function installWarmSystemRuntime({
  App,
  config: initialConfig,
  shellId = crypto.randomUUID(),
  loadAdmin,
  loadNewInitializers,
  loadPluginFromModulePreload,
  registerPreloadedThemeSettings,
}) {
  const registeredCleanups = new Set();

  const origAddEventListener = EventTarget.prototype.addEventListener;
  const origRemoveEventListener = EventTarget.prototype.removeEventListener;
  const origSetTimeout = window.setTimeout.bind(window);
  const origClearTimeout = window.clearTimeout.bind(window);
  const origSetInterval = window.setInterval.bind(window);
  const origClearInterval = window.clearInterval.bind(window);
  const origRAF = window.requestAnimationFrame.bind(window);
  const origCancelRAF = window.cancelAnimationFrame.bind(window);
  const origFetch = window.fetch.bind(window);

  const trackedListeners = [];
  const trackedTimeouts = new Set();
  const trackedIntervals = new Set();
  const trackedRAFs = new Set();
  let tracking = false;

  EventTarget.prototype.addEventListener = function (type, listener, options) {
    if (tracking && listener && isTrackedTarget(this)) {
      const capture = listenerCapture(options);
      const exists = trackedListeners.some(
        (entry) =>
          entry.target === this &&
          entry.type === type &&
          entry.listener === listener &&
          entry.capture === capture
      );
      if (!exists) {
        trackedListeners.push({ target: this, type, listener, capture });
      }
    }
    return origAddEventListener.call(this, type, listener, options);
  };

  EventTarget.prototype.removeEventListener = function (
    type,
    listener,
    options
  ) {
    if (listener && isTrackedTarget(this)) {
      const capture = listenerCapture(options);
      for (let i = trackedListeners.length - 1; i >= 0; i--) {
        const entry = trackedListeners[i];
        if (
          entry.target === this &&
          entry.type === type &&
          entry.listener === listener &&
          entry.capture === capture
        ) {
          trackedListeners.splice(i, 1);
          break;
        }
      }
    }
    return origRemoveEventListener.call(this, type, listener, options);
  };

  window.setTimeout = function (fn, delay, ...args) {
    if (!tracking) {
      return origSetTimeout(fn, delay, ...args);
    }

    let id;
    if (typeof fn === "function") {
      id = origSetTimeout(
        (...cbArgs) => {
          trackedTimeouts.delete(id);
          return fn(...cbArgs);
        },
        delay,
        ...args
      );
    } else {
      id = origSetTimeout(fn, delay, ...args);
    }
    trackedTimeouts.add(id);
    return id;
  };

  window.clearTimeout = function (id) {
    trackedTimeouts.delete(id);
    return origClearTimeout(id);
  };

  window.setInterval = function (fn, delay, ...args) {
    const id = origSetInterval(fn, delay, ...args);
    if (tracking) {
      trackedIntervals.add(id);
    }
    return id;
  };

  window.clearInterval = function (id) {
    trackedIntervals.delete(id);
    return origClearInterval(id);
  };

  window.requestAnimationFrame = function (cb) {
    if (!tracking) {
      return origRAF(cb);
    }

    let id;
    id = origRAF((ts) => {
      trackedRAFs.delete(id);
      return cb(ts);
    });
    trackedRAFs.add(id);
    return id;
  };

  window.cancelAnimationFrame = function (id) {
    trackedRAFs.delete(id);
    return origCancelRAF(id);
  };

  const integrityEntries = [
    [
      "HTMLCanvasElement.prototype.toBlob",
      () => HTMLCanvasElement.prototype.toBlob,
    ],
    [
      "HTMLVideoElement.prototype.videoWidth",
      () =>
        Object.getOwnPropertyDescriptor(
          HTMLVideoElement.prototype,
          "videoWidth"
        )?.get,
    ],
    [
      "HTMLVideoElement.prototype.videoHeight",
      () =>
        Object.getOwnPropertyDescriptor(
          HTMLVideoElement.prototype,
          "videoHeight"
        )?.get,
    ],
    ["URL.createObjectURL", () => URL.createObjectURL],
    ["URL.revokeObjectURL", () => URL.revokeObjectURL],
    ["URL.parse", () => URL.parse],
    ["navigator.storage.estimate", () => navigator.storage?.estimate],
    ["window.visualViewport", () => window.visualViewport],
    [
      "window.visualViewport.ownProps",
      () =>
        window.visualViewport
          ? Object.getOwnPropertyNames(window.visualViewport).join(",")
          : "",
    ],
    ["console.warn", () => console.warn], // eslint-disable-line no-console
    ["console.error", () => console.error], // eslint-disable-line no-console
    ["window.fetch", () => window.fetch],
    ["XMLHttpRequest.prototype.open", () => XMLHttpRequest.prototype.open],
    ["XMLHttpRequest.prototype.send", () => XMLHttpRequest.prototype.send],
    ["window.Date", () => window.Date],
    ["Date.now", () => Date.now],
    ["performance.now", () => performance.now],
    ["window.setTimeout", () => window.setTimeout],
    ["window.setInterval", () => window.setInterval],
    ["window.requestAnimationFrame", () => window.requestAnimationFrame],
    [
      "EventTarget.prototype.addEventListener",
      () => EventTarget.prototype.addEventListener,
    ],
    [
      "EventTarget.prototype.removeEventListener",
      () => EventTarget.prototype.removeEventListener,
    ],
    ["window.matchMedia", () => window.matchMedia],
    ["window.scrollTo", () => window.scrollTo],
    ["window.open", () => window.open],
    ["window.alert", () => window.alert],
    ["window.confirm", () => window.confirm],
    ["window.prompt", () => window.prompt],
  ].map(([name, getter]) => ({ name, getter, expected: getter() }));

  function checkIntegrity() {
    for (const entry of integrityEntries) {
      if (!Object.is(entry.getter(), entry.expected)) {
        return entry.name;
      }
    }
    return null;
  }

  function clearTrackedRealm() {
    tracking = false;

    for (const target of TRACKED_TARGETS()) {
      if (target) {
        try {
          $(target).off();
        } catch {}
      }
    }

    for (const entry of trackedListeners.splice(0)) {
      try {
        origRemoveEventListener.call(
          entry.target,
          entry.type,
          entry.listener,
          entry.capture
        );
      } catch {}
    }

    for (const id of trackedTimeouts) {
      origClearTimeout(id);
    }
    trackedTimeouts.clear();

    for (const id of trackedIntervals) {
      origClearInterval(id);
    }
    trackedIntervals.clear();

    for (const id of trackedRAFs) {
      origCancelRAF(id);
    }
    trackedRAFs.clear();
  }

  const preexistingObserved = new Set([
    ...ASYNC_OBSERVERS.keys(),
    ...SYNC_OBSERVERS.keys(),
  ]);

  const initialHeadNodes = new Set(document.head.children);
  const initialBodyNodes = new Set(document.body.children);
  const initialShellKeyBase = computeRuntimeKey(document, "");
  let adminLoaded = Boolean(
    document.querySelector('#data-discourse-setup[data-is-staff="true"]')
  );
  const loadedStaffExtraLocales = new Set(
    [...document.querySelectorAll("script[src]")]
      .map((s) => s.getAttribute("src"))
      .filter(isStaffExtraLocaleScript)
  );
  const loadedPluginAdminHrefs = new Set(
    [
      ...document.querySelectorAll(
        'link[rel="modulepreload"][data-plugin-admin="true"]'
      ),
    ]
      .map((l) => l.getAttribute("href"))
      .filter(Boolean)
  );

  let currentApp = null;
  let parked = false;
  let bootCount = 0;

  function registerCleanup(fn) {
    if (typeof fn === "function") {
      registeredCleanups.add(fn);
    }
  }

  async function waitForBootAndPaint(timeoutMs = 15000) {
    const deadline = Date.now() + timeoutMs;
    let readyAt = null;

    await new Promise((resolve, reject) => {
      const check = () => {
        const hasEmberApp = Boolean(
          document.querySelector("#main.ember-application")
        );
        const hasPaint =
          performance.getEntriesByName("discourse-paint").length > 0;
        const hasReady =
          performance.getEntriesByName("discourse-ready").length > 0;

        if (hasEmberApp && hasPaint) {
          resolve();
          return;
        }

        if (hasEmberApp && hasReady) {
          readyAt ??= Date.now();
          if (Date.now() - readyAt >= 500) {
            resolve();
            return;
          }
        }

        if (Date.now() >= deadline) {
          reject(
            new Error(
              `Timed out waiting for warm boot (emberApp=${hasEmberApp}, ready=${hasReady}, paint=${hasPaint})`
            )
          );
          return;
        }

        origSetTimeout(check, 2);
      };
      check();
    });

    if (typeof window.clientSettled === "function") {
      await window.clientSettled(timeoutMs);
    }
  }

  async function teardown({
    preserveStorage = false,
    expectedShellId,
    expectedOrigin,
  } = {}) {
    if (expectedShellId !== undefined && expectedShellId !== shellId) {
      return { ok: false, reason: "shell_id_mismatch" };
    }

    if (expectedOrigin && window.location.origin !== expectedOrigin) {
      return { ok: false, reason: "origin_mismatch" };
    }

    const mutated = checkIntegrity();
    if (mutated) {
      return { ok: false, reason: `mutated_global:${mutated}` };
    }

    if (window.MathJax) {
      return { ok: false, reason: "mathjax_loaded" };
    }

    if (window.katex || document.querySelector("link[href*='katex']")) {
      return { ok: false, reason: "katex_loaded" };
    }

    if (document.referrer) {
      try {
        Object.defineProperty(document, "referrer", {
          configurable: true,
          get: () => "",
        });
      } catch {
        return { ok: false, reason: "non_empty_referrer" };
      }
    }

    delete globalThis.__discourseSystemTestFastDraftAutosave;

    const app = currentApp;
    currentApp = null;

    if (app || !parked) {
      resetMessageBus();

      if (typeof window.clientSettled === "function") {
        window.clientSettled.abortPendingRequests?.();
      }

      if (app) {
        try {
          app._runInitializer("instanceInitializers", (_, initializer) => {
            initializer.teardown?.();
          });

          app._runInitializer("initializers", (_, initializer) => {
            initializer.teardown?.();
          });
        } catch (error) {
          return {
            ok: false,
            reason: `initializer_teardown_error:${error?.message || error}`,
          };
        }

        try {
          WebauthnAbortHandler.controller?.abort();
        } catch {}

        try {
          window.pswp?.destroy();
          delete window.pswp;
        } catch {}

        try {
          runloop.run(() => {
            app.destroy();
          });
        } catch (error) {
          return {
            ok: false,
            reason: `app_destroy_error:${error?.message || error}`,
          };
        }

        runloop._backburner?.cancelTimers?.();

        for (const map of [ASYNC_OBSERVERS, SYNC_OBSERVERS]) {
          for (const observed of map.keys()) {
            if (!preexistingObserved.has(observed)) {
              map.delete(observed);
            }
          }
        }

        if (globalThis.emberInspectorApps) {
          globalThis.emberInspectorApps = globalThis.emberInspectorApps.filter(
            (entry) => entry.app !== app
          );
        }
      }

      try {
        resetAppState({ resetSingletons: true });
        for (const cleanup of registeredCleanups) {
          cleanup();
        }
      } catch (error) {
        return {
          ok: false,
          reason: `reset_app_state_error:${error?.message || error}`,
        };
      }

      I18n.verbose = false;
      EmbedMode.enabled = false;
      setupS3CDN(null, null);
      setDefaultOwner(null);
      setURLContainer(null);
    }

    clearTrackedRealm();

    const main = document.getElementById("main");
    if (main) {
      main.innerHTML = "";
      main.className = "";
      main.removeAttribute("style");
    }

    for (const child of [...document.body.children]) {
      const keep =
        child.tagName === "DISCOURSE-ASSETS" ||
        child.id === "main" ||
        child.id === "hidden-login-form" ||
        child.tagName === "SCRIPT" ||
        (initialBodyNodes.has(child) &&
          child.id !== "d-splash" &&
          child.tagName !== "NOSCRIPT");
      if (!keep) {
        child.remove();
      }
    }

    for (const child of [...document.head.children]) {
      if (
        ((child.tagName === "STYLE" && !child.dataset.rolldownModuleId) ||
          (child.tagName === "LINK" && child.rel === "stylesheet")) &&
        !initialHeadNodes.has(child)
      ) {
        child.remove();
      }
    }

    document.documentElement.removeAttribute("class");
    document.documentElement.removeAttribute("style");
    for (const attr of [...document.body.attributes]) {
      document.body.removeAttribute(attr.name);
    }
    window.scrollTo(0, 0);

    if (!preserveStorage) {
      try {
        sessionStorage.clear();
      } catch {}
      try {
        localStorage.clear();
      } catch {}
      window.name = "";
      try {
        window.history.replaceState(null, "", "/__warm_fallback__");
      } catch {}
    }
    performance.clearMarks();
    performance.clearMeasures();
    performance.clearResourceTimings();

    parked = true;
    return { ok: true, bootCount };
  }

  async function signIn(url, expectedShellId) {
    if (expectedShellId !== undefined && expectedShellId !== shellId) {
      return { ok: false, reason: "shell_id_mismatch" };
    }

    if (!parked) {
      return { ok: false, reason: "not_parked" };
    }

    try {
      const response = await origFetch(url, { credentials: "same-origin" });
      const body = await response.text();
      if (
        response.status === 200 &&
        /^Signed in to .+ successfully$/.test(body)
      ) {
        window.history.replaceState(null, "", response.url);
        const main = document.getElementById("main");
        if (main) {
          main.textContent = body;
        }
        return { ok: true, status: response.status, body };
      }
      return {
        ok: false,
        reason: "unexpected_response",
        status: response.status,
        body,
      };
    } catch (error) {
      return { ok: false, reason: `fetch_error:${error?.message || error}` };
    }
  }

  async function warmVisit(
    url,
    expectedCspKey,
    expectedShellId,
    { pushHistory = false } = {}
  ) {
    if (expectedShellId !== undefined && expectedShellId !== shellId) {
      return { adopted: false, reason: "shell_id_mismatch" };
    }

    if (!parked) {
      return { adopted: false, reason: "not_parked" };
    }

    let response;
    let html;
    try {
      response = await origFetch(url, {
        credentials: "same-origin",
        headers: {
          Accept: "text/html",
          "X-Discourse-Warm-Visit": "1",
        },
        redirect: "follow",
      });
      html = await response.text();
    } catch (error) {
      return {
        adopted: false,
        reason: `fetch_error:${error?.message || error}`,
      };
    }

    const requestedHash = (() => {
      try {
        return new URL(url, window.location.href).hash || "";
      } catch {
        return "";
      }
    })();
    const finalUrl =
      requestedHash && !response.url.includes("#")
        ? `${response.url}${requestedHash}`
        : response.url;

    if (response.status !== 200) {
      return {
        adopted: false,
        reason: `status_${response.status}`,
        finalUrl,
      };
    }

    const contentType = response.headers.get("content-type") || "";
    if (!contentType.includes("text/html")) {
      return { adopted: false, reason: "non_html", finalUrl };
    }

    try {
      if (new URL(finalUrl).origin !== window.location.origin) {
        return { adopted: false, reason: "cross_origin", finalUrl };
      }
    } catch {
      return { adopted: false, reason: "invalid_url", finalUrl };
    }

    const fetchedDoc = new DOMParser().parseFromString(html, "text/html");
    const preloadedEl = fetchedDoc.getElementById("data-preloaded");
    if (!preloadedEl) {
      return { adopted: false, reason: "missing_preloaded", finalUrl };
    }

    const setupEl = fetchedDoc.getElementById("data-discourse-setup");
    if (setupEl?.dataset.warmSystemRuntime !== "true") {
      return { adopted: false, reason: "warm_disabled_on_response", finalUrl };
    }

    const fetchedCsp = response.headers.get("x-discourse-warm-csp") || "";
    const expectedKey = {
      ...initialShellKeyBase,
      csp: expectedCspKey || "",
    };
    const actualKey = computeRuntimeKey(fetchedDoc, fetchedCsp);
    const diffField = diffRuntimeKeys(expectedKey, actualKey);

    if (diffField) {
      return {
        adopted: false,
        reason: `runtime_key_mismatch:${diffField}`,
        finalUrl,
      };
    }

    if (adminLoaded && setupEl.dataset.isStaff !== "true") {
      return { adopted: false, reason: "staff_to_non_staff", finalUrl };
    }

    const fetchedStaffExtraLocales = new Set(
      [...fetchedDoc.querySelectorAll("script[src]")]
        .map((s) => s.getAttribute("src"))
        .filter(isStaffExtraLocaleScript)
    );
    for (const src of loadedStaffExtraLocales) {
      if (!fetchedStaffExtraLocales.has(src)) {
        return {
          adopted: false,
          reason: "staff_extra_locale_removed",
          finalUrl,
        };
      }
    }

    const fetchedPluginAdminHrefs = new Set(
      [
        ...fetchedDoc.querySelectorAll(
          'link[rel="modulepreload"][data-plugin-admin="true"]'
        ),
      ]
        .map((l) => l.getAttribute("href"))
        .filter(Boolean)
    );
    for (const href of loadedPluginAdminHrefs) {
      if (!fetchedPluginAdminHrefs.has(href)) {
        return {
          adopted: false,
          reason: "plugin_admin_bundle_removed",
          finalUrl,
        };
      }
    }

    try {
      performance.clearMarks();
      performance.clearMeasures();
      performance.mark("discourse-init");

      if (pushHistory) {
        window.history.pushState(null, "", finalUrl);
      } else {
        window.history.replaceState(null, "", finalUrl);
      }

      for (const attr of [...document.documentElement.attributes]) {
        if (!fetchedDoc.documentElement.hasAttribute(attr.name)) {
          document.documentElement.removeAttribute(attr.name);
        }
      }
      for (const attr of [...fetchedDoc.documentElement.attributes]) {
        document.documentElement.setAttribute(attr.name, attr.value);
      }
      document.documentElement.removeAttribute("style");

      for (const attr of [...document.body.attributes]) {
        if (!fetchedDoc.body.hasAttribute(attr.name)) {
          document.body.removeAttribute(attr.name);
        }
      }
      for (const attr of [...fetchedDoc.body.attributes]) {
        document.body.setAttribute(attr.name, attr.value);
      }
      EmbedMode.init();

      document.title = fetchedDoc.title;

      for (const selector of SYNCED_HEAD_SINGLE_SELECTORS) {
        syncSingleElement(document.head, fetchedDoc, selector);
      }

      for (const selector of SYNCED_HEAD_MULTI_SELECTORS) {
        syncElementBySelector(document.head, fetchedDoc, selector);
      }
      syncElementBySelector(
        document.head,
        fetchedDoc,
        'script[type="application/ld+json"]'
      );
      syncElementBySelector(
        document.head,
        fetchedDoc,
        'link[rel="modulepreload"][data-plugin-admin="true"]'
      );

      const configMeta = document.querySelector(
        'meta[name="discourse/config/environment"]'
      );
      const parsedConfig = syncConfigModule(configMeta);

      const existingLoginForm = document.getElementById("hidden-login-form");
      const incomingLoginForm = fetchedDoc.getElementById("hidden-login-form");
      if (!incomingLoginForm) {
        existingLoginForm?.remove();
      } else {
        const importedForm = document.importNode(incomingLoginForm, true);
        if (existingLoginForm) {
          existingLoginForm.replaceWith(importedForm);
        } else {
          document.getElementById("main")?.after(importedForm);
        }
      }

      document.querySelectorAll("noscript").forEach((el) => el.remove());

      const livePreloaded = document.getElementById("data-preloaded");
      if (livePreloaded) {
        livePreloaded.textContent = preloadedEl.textContent;
      }

      await syncStylesheets(fetchedDoc, origSetTimeout);

      let loadedNewModules = false;
      if (setupEl.dataset.isStaff === "true" && !adminLoaded && loadAdmin) {
        await loadAdmin();
        adminLoaded = true;
        loadedNewModules = true;
      }

      if (loadPluginFromModulePreload) {
        const newPluginAdminLinks = [
          ...fetchedDoc.querySelectorAll(
            'link[rel="modulepreload"][data-plugin-admin="true"]'
          ),
        ].filter((link) => {
          const href = link.getAttribute("href");
          return href && !loadedPluginAdminHrefs.has(href);
        });

        if (newPluginAdminLinks.length > 0) {
          const existingModules = new Set(
            Object.keys(window.requirejs.entries)
          );
          await Promise.all(
            newPluginAdminLinks.map((link) => {
              const rawHref = link.getAttribute("href");
              loadedPluginAdminHrefs.add(rawHref);
              return loadPluginFromModulePreload({
                dataset: link.dataset,
                href: new URL(rawHref, window.location.origin).href,
              });
            })
          );
          loadNewInitializers?.(App, existingModules);
          loadedNewModules = true;
        }
      }

      if (loadedNewModules) {
        expireModuleTrieCache();
      }

      const staffExtraLocales = [...fetchedStaffExtraLocales].filter(
        (src) => !loadedStaffExtraLocales.has(src)
      );
      if (staffExtraLocales.length > 0) {
        for (const src of staffExtraLocales) {
          await import(
            /* @vite-ignore */ new URL(src, window.location.origin).href
          );
          loadedStaffExtraLocales.add(src);
        }
        I18n.loadData();
      }

      const main = document.getElementById("main");
      if (main) {
        main.innerHTML = "";
        main.className = "";
      }

      try {
        window.pswp?.destroy();
        delete window.pswp;
      } catch {}

      PreloadStore.reset();
      populatePreloadStore();
      registerPreloadedThemeSettings();

      tracking = true;
      parked = false;
      bootCount += 1;
      currentApp = App.create(parsedConfig.detail);

      await waitForBootAndPaint();

      return { adopted: true, url: window.location.href, bootCount };
    } catch (error) {
      try {
        window.history.replaceState(null, "", "/__warm_fallback__");
      } catch {}
      return {
        adopted: false,
        reason: `boot_error:${error?.message || error}`,
        finalUrl,
      };
    }
  }

  async function softVisit(url, expectedCspKey, expectedShellId) {
    if (expectedShellId !== undefined && expectedShellId !== shellId) {
      return { adopted: false, reason: "shell_id_mismatch" };
    }

    try {
      const target = new URL(url, window.location.href);
      const current = new URL(window.location.href);
      if (
        target.origin === current.origin &&
        target.pathname === current.pathname &&
        target.search === current.search &&
        target.hash !== current.hash
      ) {
        return { adopted: false, reason: "same_doc_hash" };
      }
    } catch {}

    if (!parked) {
      if (typeof window.onbeforeunload === "function") {
        return { adopted: false, reason: "beforeunload_handler" };
      }

      const beforeUnloadEvent = new Event("beforeunload", { cancelable: true });
      window.dispatchEvent(beforeUnloadEvent);
      if (beforeUnloadEvent.defaultPrevented) {
        return { adopted: false, reason: "beforeunload_prevented" };
      }

      window.dispatchEvent(
        new PageTransitionEvent("pagehide", { persisted: false })
      );

      const td = await teardown({ preserveStorage: true, expectedShellId });
      if (!td.ok) {
        return { adopted: false, reason: td.reason || "teardown_failed" };
      }
    }

    const result = await warmVisit(url, expectedCspKey, expectedShellId, {
      pushHistory: true,
    });
    if (!result.adopted) {
      try {
        window.history.replaceState(null, "", "/__warm_fallback__");
      } catch {}
    }
    return result;
  }

  window.__discourseWarmRuntime = {
    shellId,
    registerCleanup,
    teardown,
    signIn,
    warmVisit,
    softVisit,
  };

  tracking = true;
  bootCount = 1;
  currentApp = App.create(initialConfig.detail);
  currentApp.start();
}
