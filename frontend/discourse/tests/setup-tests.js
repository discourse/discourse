/* eslint-disable simple-import-sort/imports */
import { noteKeyboardEvidence } from "discourse/services/capabilities";
import Application from "discourse/app";
import "./loader-shims.js";
import "discourse/static/markdown-it";
/* eslint-enable simple-import-sort/imports */

import { ASYNC_OBSERVERS, SYNC_OBSERVERS } from "@ember/-internals/metal";
import { run } from "@ember/runloop";
import {
  getSettledState,
  isSettled,
  pauseTest,
  registerHook,
  setApplication,
} from "@ember/test-helpers";
import $ from "jquery";
import "message-bus-client";
// Captures `setTimeout` when evaluated, so it must load before a test can fake timers
import "pikaday";
import * as FakerModule from "@faker-js/faker";
import QUnit from "qunit";
import sinon from "sinon";
import { clearExtraAttributes } from "discourse/data/extra-attributes";
import { removeCookie } from "discourse/lib/cookie";
import { setDefaultOwner } from "discourse/lib/get-owner";
import { setupS3CDN, setupURL } from "discourse/lib/get-url";
import { setLoadedFaker } from "discourse/lib/load-faker";
import PreloadStore from "discourse/lib/preload-store";
import { loadSprites } from "discourse/lib/svg-sprite-loader";
import { resetSettings as resetThemeSettings } from "discourse/lib/theme-settings-store";
import { WebauthnAbortHandler } from "discourse/lib/webauthn";
import { resetCategoryCache } from "discourse/models/category";
import Session from "discourse/models/session";
import User from "discourse/models/user";
import { disableCloaking } from "discourse/modifiers/post-stream-viewport-tracker";
import SiteSettingService from "discourse/services/site-settings";
import { flushMap } from "discourse/services/store";
import pretender, {
  applyDefaultHandlers,
  pretenderHelpers,
  resetPretender,
} from "discourse/tests/helpers/create-pretender";
import { setupDeprecationCounter } from "discourse/tests/helpers/deprecation-counter";
import { clearState as clearPresenceState } from "discourse/tests/helpers/presence-pretender";
import {
  applyPretender,
  resetSite,
  testCleanup,
  testsInitialized,
  testsTornDown,
} from "discourse/tests/helpers/qunit-helpers";
import { configureRaiseOnDeprecation } from "discourse/tests/helpers/raise-on-deprecation";
import {
  currentSettings,
  resetSettings,
} from "discourse/tests/helpers/site-settings";
import setupNavigationGuard from "discourse/tests/navigation-guard";
import {
  disableLoadMoreObserver,
  enableLoadMoreObserver,
} from "discourse/ui-kit/d-load-more";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";

let cancelled = false;
let started = false;

function createApplication(config) {
  const app = Application.create(config);

  setApplication(app);

  // Production's autoboot builds the ApplicationInstance before initializers run, and they
  // rely on its container. ember-qunit only builds one after booting the app, so build it
  // up front and have ember-qunit boot this one.
  const instance = app.buildInstance();
  app.__container__ = instance.__container__;
  app.buildInstance = () => instance;
  setDefaultOwner(app.__container__);

  if (!started) {
    app.instanceInitializer({
      name: "test-helper",
      initialize: testsInitialized,
      teardown: testsTornDown,
    });

    app.start();
    started = true;
  }

  return app;
}

function setupToolbar() {
  // Most default toolbar items aren't useful for Discourse
  QUnit.config.urlConfig = QUnit.config.urlConfig.filter(
    (c) =>
      ![
        "noglobals",
        "nolint",
        "devmode",
        "dockcontainer",
        "nocontainer",
      ].includes(c.id)
  );

  QUnit.config.urlConfig.push({
    id: "loop",
    label: "Loop until failure",
    value: "1",
  });

  QUnit.config.urlConfig.push({
    id: "target",
    label: "Target",
    value: [
      "core",
      "plugins",
      "theme-qunit",
      "-----",
      ...(window._discourseQunitPluginNames || []),
    ],
  });

  QUnit.begin(() => {
    const select = document.querySelector(
      `#qunit-testrunner-toolbar [name=target]`
    );

    const testingThemeId = parseInt(
      document.querySelector("script[data-theme-id]")?.dataset.themeId,
      10
    );
    if (testingThemeId) {
      select.innerHTML = `<option selected>theme id ${testingThemeId}</option>`;
      select.disabled = true;
      return;
    }

    select.value ||= "core";
    select.querySelector("option:not([value])").remove();
    select.querySelector("option[value=-----]").disabled = true;
    select.querySelector("option[value=plugins]").innerText =
      "all plugins (not recommended)";
  });

  // Abort tests when the qunit controls are clicked
  document.querySelector("#qunit").addEventListener("click", ({ target }) => {
    if (!target.closest("#qunit-testrunner-toolbar")) {
      // Outside toolbar, carry on
      return;
    }

    if (target.closest("label[for=qunit-urlconfig-hidepassed]")) {
      // This one can be toggled during tests, carry on
      return;
    }

    if (["INPUT", "SELECT", "LABEL"].includes(target.tagName)) {
      cancelled = true;
      document.querySelector("#qunit-abort-tests-button")?.click();
    }
  });
}

function reportMemoryUsageAfterTests() {
  QUnit.done(() => {
    const usageBytes = performance.memory?.usedJSHeapSize;
    let result;
    if (usageBytes) {
      result = `${(usageBytes / Math.pow(2, 30)).toFixed(3)}GB`;
    } else {
      result = "(performance.memory api unavailable)";
    }

    writeSummaryLine(`Used JS Heap Size: ${result}`);
  });
}

/**
 * Sends the reporter how many tests this page will run, as soon as the run
 * starts. `runStart` counts only the tests that pass the active filters,
 * unlike the `totalTests` that `QUnit.begin` receives.
 */
function reportTestTotal() {
  QUnit.on("runStart", ({ testCounts }) => {
    window.Testem.useCustomAdapter(function (socket) {
      socket.emit("test-metadata", "test-total", {
        page: window.location.href,
        total: testCounts.total,
      });
    });
  });
}

function writeSummaryLine(message) {
  // eslint-disable-next-line no-console
  console.log(`\n${message}\n`);
  if (window.Testem) {
    window.Testem.useCustomAdapter(function (socket) {
      socket.emit("test-metadata", "summary-line", {
        message,
      });
    });
  }
}

export default async function setupTests(config) {
  const target = getUrlParameter("target") || "core";

  disableCloaking();

  const deprecationCounter = setupDeprecationCounter({
    QUnit,
    origin: target,
  });

  QUnit.config.hidepassed = true;
  QUnit.config.testTimeout = 60_000;

  // Available in tests without an import
  window.pauseTest = pauseTest;

  // Stop the message bus so we don't get ajax calls
  window.MessageBus.stop();

  const setupDataElement = document.getElementById("data-discourse-setup");
  const setupData = setupDataElement.dataset;
  setupDataElement.remove();

  await loadSprites(setupData.svgSpritePath, "fontawesome");

  // Shortcuts render only when a keyboard is likely; assume one before the
  // first test, and after each test in testCleanup, so rendering does not
  // depend on the test browser's pointer.
  noteKeyboardEvidence();

  const headlessTestem =
    window.Testem && navigator.userAgent.includes("HeadlessChrome");

  if (typeof MessageChannel === "function") {
    const { port1, port2 } = new MessageChannel();
    const pending = [];
    port1.onmessage = () => {
      pending.shift()?.();
    };
    const resetTimerNesting = () =>
      new Promise((resolve) => {
        pending.push(resolve);
        port2.postMessage(null);
      });

    for (const helper of [
      "render",
      "visit",
      "click",
      "doubleClick",
      "tap",
      "focus",
      "blur",
      "fillIn",
      "typeIn",
      "select",
      "tab",
      "scrollTo",
      "triggerEvent",
      "triggerKeyEvent",
    ]) {
      registerHook(helper, "end", resetTimerNesting);
    }

    QUnit.hooks.beforeEach(resetTimerNesting);
  }

  // In the browser UI, toolbar changes and manual reloads navigate on purpose
  if (window.Testem) {
    setupNavigationGuard({
      qunit: QUnit,
      navigation: window.navigation,
      storage: window.sessionStorage,
    });
  }

  const preexistingObserved = new Set([
    ...ASYNC_OBSERVERS.keys(),
    ...SYNC_OBSERVERS.keys(),
  ]);

  // Tests change settings through currentSettings(), so the service must be that object
  SiteSettingService.create = currentSettings;

  const reportRequests = getUrlParameter("report_requests") === "1";

  pretender.prepareBody = function (body) {
    if (typeof body === "object") {
      return JSON.stringify(body);
    }
    return body;
  };

  if (reportRequests) {
    pretender.handledRequest = function (verb, path) {
      // eslint-disable-next-line no-console
      console.log("REQ: " + verb + " " + path);
    };
  }

  pretender.unhandledRequest = function (verb, path) {
    if (reportRequests) {
      // eslint-disable-next-line no-console
      console.log("REQ: " + verb + " " + path + " missing");
    }

    const error =
      "Unhandled request in test environment: " + path + " (" + verb + ")";

    // eslint-disable-next-line no-console
    console.error(error);
    throw new Error(error);
  };

  pretender.checkPassthrough = (request) =>
    request.requestHeaders["Discourse-Script"];

  let app;
  QUnit.testStart(async function (ctx) {
    resetSettings();
    resetThemeSettings();

    app = createApplication(config);

    setupURL(setupData.cdn, "http://localhost:3000", setupData.baseUri, {
      snapshot: true,
    });
    if (setupData.s3BaseUrl) {
      setupS3CDN(setupData.s3BaseUrl, setupData.s3Cdn, { snapshot: true });
    } else {
      setupS3CDN(null, null, { snapshot: true });
    }

    applyDefaultHandlers();
    applyPretender(ctx.module, pretender, pretenderHelpers());

    Session.resetCurrent();
    User.resetCurrent();

    PreloadStore.reset();
    resetSite();

    resetCategoryCache();

    // Access the container that's set up in createApplication
    const scrollManager = app.__container__.lookup("service:scroll-manager");
    sinon.stub(scrollManager, "bindScrolling");
    sinon.stub(scrollManager, "unbindScrolling");

    disableLoadMoreObserver();

    // Rendering tests mount in a zero-height container, so a virtualizer would compute an
    // empty window and render nothing. Disable it globally (opt back in per-test with
    // enableVirtualization) so tests mount every row; mirrors disableLoadMoreObserver.
    //
    // The fallback is a different code path, in which a row's index and its item can
    // never disagree. A consumer whose behaviour depends on windowing therefore needs
    // its own module that opts back in, or its suite says nothing about what ships.
    disableVirtualization();

    Object.defineProperty(window.navigator, "language", {
      get: () => "en-US",
      configurable: true,
    });
  });

  QUnit.testDone(function () {
    testCleanup(app);

    // A pending ceremony never settles in headless Chrome, so it would retain the app
    WebauthnAbortHandler.controller?.abort();

    // An open lightbox is a window global that would stop later tests opening one
    window.pswp?.destroy();

    // Test modules can keep fakes after the test; their unformatted error stacks,
    // call history and pending timers would retain the test's owner
    for (const fake of sinon.getFakes()) {
      delete fake.stackTraceError;
    }
    sinon.resetHistory();
    sinon.clock?.reset();
    sinon.restore();

    // Destroy the previous Application so its entire dependency graph
    // (ApplicationInstance, container, registry, services, etc.) can be GC'd.
    // Without this, every test leaks an Application which is never torn down.
    run(() => {
      app.destroy();
    });

    // Ember keeps observed objects in global maps until they're destroyed,
    // which models never are
    for (const map of [ASYNC_OBSERVERS, SYNC_OBSERVERS]) {
      for (const observed of map.keys()) {
        if (!preexistingObserved.has(observed)) {
          map.delete(observed);
        }
      }
    }

    // The inspector shim's global list would otherwise pin the destroyed app's registry.
    globalThis.emberInspectorApps = globalThis.emberInspectorApps?.filter(
      (entry) => entry.app !== app
    );

    resetPretender();
    clearPresenceState();

    document.body.removeAttribute("class");
    let html = document.documentElement;
    html.removeAttribute("class");
    html.removeAttribute("style");
    let testing = document.getElementById("ember-testing");
    testing.removeAttribute("class");
    testing.removeAttribute("style");

    const testContainer = document.getElementById("ember-testing-container");
    testContainer.scrollTop = 0;
    testContainer.scrollLeft = 0;

    flushMap();
    clearExtraAttributes();

    window.MessageBus.unsubscribe("*");
    localStorage.clear();
    if (headlessTestem) {
      // Chrome keeps logged objects alive for DevTools even when it's closed
      // eslint-disable-next-line no-console
      console.clear();
    }
    // Color preferences persist in cookies, which would force a later test's color mode
    removeCookie("forced_color_mode", { path: "/" });
    removeCookie("color_scheme_id", { path: "/" });
    removeCookie("dark_scheme_id", { path: "/" });
    // Entering the login or signup route stores the test page URL here, and a
    // later profile save would navigate to it
    removeCookie("destination_url");
    enableLoadMoreObserver();
    enableVirtualization();

    // Release the app reference so the destroyed app isn't retained
    // by this closure until the next test creates a new one.
    app = null;
  });

  if (getUrlParameter("loop")) {
    QUnit.done(({ failed }) => {
      if (failed === 0 && !cancelled) {
        window.location.reload();
      }
    });
  }

  const hasPluginJs = !!document.querySelector(
    "link[rel=modulepreload][data-plugin-name], script[data-plugin-name]"
  );
  const hasThemeJs = !!document.querySelector(
    "link[rel=modulepreload][data-theme-id], script[data-theme-id]"
  );

  // forces 0 as duration for all jquery animations
  $.fx.off = true;

  if (headlessTestem) {
    // Nobody sees this report, and it keeps every passed test's DOM to unhide later
    QUnit.config.reporters.html = false;
  } else {
    setupToolbar();
  }
  if (getUrlParameter("report_memory") === "1") {
    reportMemoryUsageAfterTests();
  }
  // With load balancing, test modules load one at a time after the run
  // starts, so no page knows its total up front.
  if (window.Testem && !getUrlParameter("loadBalance")) {
    reportTestTotal();
  }
  patchFailedAssertion();

  setLoadedFaker(FakerModule);

  // core tests run without loading plugins or themes
  const isCoreTest = !hasPluginJs && !hasThemeJs;
  const isPreinstalledPluginTest = !!document.querySelector(
    `link[rel=modulepreload][data-plugin-name="${CSS.escape(target)}"][data-preinstalled="true"]`
  );
  const isPreinstalledThemeTest = !!document.querySelector(
    `link[rel=modulepreload][data-theme-id][data-preinstalled="true"]`
  );

  if (
    config.RAISE_ON_DEPRECATION ??
    (isCoreTest || isPreinstalledPluginTest || isPreinstalledThemeTest)
  ) {
    configureRaiseOnDeprecation();
    deprecationCounter.failTestsThatCountDeprecations(QUnit);
  }
}

function getUrlParameter(name) {
  const queryParams = new URLSearchParams(window.location.search);
  return queryParams.get(name);
}

function patchFailedAssertion() {
  const oldPushResult = QUnit.assert.pushResult;

  QUnit.assert.pushResult = function (resultInfo) {
    if (!resultInfo.result && !isSettled()) {
      const settledState = getSettledState();
      let stateString = Object.entries(settledState)
        .filter(([, value]) => value === true)
        .map(([key]) => key)
        .join(", ");

      if (settledState.pendingRequestCount > 0) {
        stateString += `, pending requests: ${settledState.pendingRequestCount}`;
      }

      // eslint-disable-next-line no-console
      console.warn(
        `ℹ️ Hint: when the assertion failed, the Ember runloop was not in a settled state. Maybe you missed an \`await\` further up the test? Or maybe you need to manually add \`await settled()\` before your assertion? (${stateString})`
      );
    }

    oldPushResult.call(this, resultInfo);
  };
}
