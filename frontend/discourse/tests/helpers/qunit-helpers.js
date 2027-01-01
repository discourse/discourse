import { run } from "@ember/runloop";
import {
  find,
  findAll,
  settled,
  triggerKeyEvent,
  typeIn,
} from "@ember/test-helpers";
import { isEmpty } from "@ember/utils";
import { setupApplicationTest } from "ember-qunit";
import QUnit, { module, test } from "qunit";
import sinon from "sinon";
import { disableA11yLiveRegionDelaysInTests } from "discourse/components/a11y/live-regions";
import { visible as isVisible } from "discourse/lib/dom-utils";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import { forceMobile } from "discourse/lib/mobile";
import { cloneJSON, deepMerge } from "discourse/lib/object";
import PreloadStore from "discourse/lib/preload-store";
import { setTestPresence } from "discourse/lib/user-presence";
import Site from "discourse/models/site";
import User from "discourse/models/user";
import { enableClearA11yAnnouncementsInTests } from "discourse/services/a11y";
import { noteKeyboardEvidence } from "discourse/services/capabilities";
import { PLATFORM_KEY_MODIFIER } from "discourse/services/keyboard-shortcuts";
import { resetAdminProviderCache } from "discourse/static/command-center/providers/admin-provider";
import { resetEngine as resetProsemirrorEngine } from "discourse/static/prosemirror/lib/markdown-it";
import { resetAppState } from "discourse/static/testing/reset-app-state";
import sessionFixtures from "discourse/tests/fixtures/session-fixtures";
import siteFixtures from "discourse/tests/fixtures/site-fixtures";
import {
  currentSettings,
  mergeSettings,
} from "discourse/tests/helpers/site-settings";
import { resetDragAndDropForTesting } from "discourse/tests/helpers/ui-kit/drag-and-drop-helper";
import I18n from "discourse-i18n";
import { setupDNativeSelectAssertions } from "./d-native-select-assertions.js";
import { setupFormKitAssertions } from "./form-kit-assertions.js";
import { setupNotificationsTrackingAssertions } from "./notifications-tracking-assertions.js";
import { cleanupTemporaryModuleRegistrations } from "./temporary-module-helper.js";
import { setupDSelectAssertions } from "./ui-kit/select/d-select-assertions.ts";

export function currentUser() {
  return User.create({
    ...cloneJSON(sessionFixtures["/session/current.json"].current_user),
    isCurrent: true,
  });
}

let _initialized = new Set();

export function testsInitialized() {
  _initialized.add(QUnit.config.current.testId);
}

export function testsTornDown() {
  _initialized.delete(QUnit.config.current.testId);
}

export function updateCurrentUser(properties) {
  run(() => {
    User.current().setProperties(properties);
  });
}

// Note: do not use this in acceptance tests. Use `loggedIn: true` instead
export function logIn(owner) {
  const user = User.resetCurrent(currentUser());

  owner?.unregister("service:current-user");
  owner?.register("service:current-user", user, {
    instantiate: false,
  });

  return user;
}

// Note: Only use if `loggedIn: true` has been used in an acceptance test
export function loggedInUser() {
  return User.current();
}

export function fakeTime(timeString, timezone = null, advanceTime = false) {
  // Without a zone, read the time in the browser zone like `moment()` does
  const now = timezone ? moment.tz(timeString, timezone) : moment(timeString);
  return sinon.useFakeTimers({
    now: now.valueOf(),
    shouldAdvanceTime: advanceTime,
    shouldClearNativeTimers: true,
  });
}

export function withFrozenTime(timeString, timezone, callback) {
  const clock = fakeTime(timeString, timezone, false);
  try {
    callback();
  } finally {
    clock.restore();
  }
}

let _pretenderCallbacks = {};

export function resetSite(extras = {}) {
  const siteAttrs = {
    ...siteFixtures["site.json"].site,
    ...extras,
  };

  PreloadStore.store("site", cloneJSON(siteAttrs));
  Site.resetCurrent();
}

export function applyPretender(name, server, helper) {
  const cb = _pretenderCallbacks[name];
  if (cb) {
    cb(server, helper);
  }
}

// Add clean up code here to run after every test
export function testCleanup(app) {
  if (_initialized.has(QUnit.config.current.testId)) {
    app._runInitializer("instanceInitializers", (_, initializer) => {
      initializer.teardown?.();
    });

    app._runInitializer("initializers", (_, initializer) => {
      initializer.teardown?.();
    });
  }

  // Run before resetAppState so any active drag releases its own adoption before
  // resetDragAdoptionForTesting force-releases unstarted registrations.
  resetDragAndDropForTesting();
  resetAppState({ resetSingletons: false });
  noteKeyboardEvidence();
  setTestPresence(true);
  resetProsemirrorEngine();
  cleanupTemporaryModuleRegistrations();
  enableClearA11yAnnouncementsInTests();
  disableA11yLiveRegionDelaysInTests();
  resetAdminProviderCache();

  for (let i = window.sessionStorage.length - 1; i >= 0; i--) {
    const key = window.sessionStorage.key(i);
    if (key?.startsWith("__test_")) {
      window.sessionStorage.removeItem(key);
    }
  }
}

function addPretenderCallback(name, fn) {
  if (name && fn) {
    if (_pretenderCallbacks[name]) {
      throw `There is already a pretender callback with module name (${name}).`;
    }

    _pretenderCallbacks[name] = fn;
  }
}

export function acceptance(name, callback) {
  name = `Acceptance: ${name}`;

  let loggedIn = false;
  let mobileView = false;
  let siteChanges;
  let settingChanges;
  let userChanges;

  const needs = {
    user(changes) {
      loggedIn = true;
      userChanges = changes;
    },
    pretender(fn) {
      addPretenderCallback(name, fn);
    },
    site(changes) {
      siteChanges = changes;
    },
    settings(changes) {
      settingChanges = changes;
    },
    mobileView() {
      mobileView = true;
    },
  };

  module(name, function (hooks) {
    needs.hooks = hooks;

    hooks.beforeEach(function () {
      I18n.testing = true;

      if (mobileView) {
        forceMobile();
      }

      if (loggedIn) {
        logIn();
        if (userChanges) {
          updateCurrentUser(userChanges);
        }

        User.current().statusManager.trackStatus();
      }

      if (settingChanges) {
        mergeSettings(settingChanges);
      }

      this.siteSettings = currentSettings();

      resetSite(siteChanges);

      this.container = getOwnerWithFallback(this);

      // Hooks added via `needs.hooks` run before ember-qunit sets the owner
      this.owner ??= this.container;
    });

    hooks.afterEach(function () {
      I18n.testing = false;
      if (loggedIn) {
        User.current().statusManager.stopTrackingStatus();
      }
    });

    callback(needs);

    setupApplicationTest(hooks);
  });
}

export function fixture(selector) {
  if (selector) {
    return document.querySelector(`#qunit-fixture ${selector}`);
  }
  return document.querySelector("#qunit-fixture");
}

QUnit.assert.blank = function (actual, message) {
  this.pushResult({
    result: isEmpty(actual),
    actual,
    message,
  });
};

QUnit.assert.present = function (actual, message) {
  this.pushResult({
    result: !isEmpty(actual),
    actual,
    message,
  });
};

QUnit.assert.containsInstance = function (collection, klass, message) {
  const result = klass.detectInstance(collection[0]);
  this.pushResult({
    result,
    message,
  });
};

setupFormKitAssertions();
setupDNativeSelectAssertions();
setupDSelectAssertions();
setupNotificationsTrackingAssertions();

export async function selectDate(selector, date) {
  const elem = document.querySelector(selector);
  elem.value = date;
  const evt = new Event("input", { bubbles: true, cancelable: false });
  elem.dispatchEvent(evt);
  elem.blur();
  await settled();
}

export function query() {
  return document.querySelector("#ember-testing").querySelector(...arguments);
}

function elementsFor(target) {
  if (isEmpty(target)) {
    return [];
  }

  if (typeof target === "string") {
    return findAll(target);
  }

  if (target instanceof Element) {
    return [target];
  }

  return Array.from(target);
}

export function invisible(selector) {
  const visibleItems = elementsFor(selector).filter(isVisible);
  if (visibleItems.length === 0) {
    return true;
  }

  const style = window.getComputedStyle(visibleItems[0]);
  return style.opacity !== "1" || style.visibility === "hidden";
}

export function visible(selector) {
  return elementsFor(selector).some(isVisible);
}

export function count(selector) {
  return elementsFor(selector).length;
}

export function exists(selector) {
  return count(selector) > 0;
}

export async function publishToMessageBus(channelPath, ...args) {
  args = cloneJSON(args);

  const promises = window.MessageBus.callbacks
    .filter((callback) => callback.channel === channelPath)
    .map((callback) => callback.func(...args));

  await Promise.allSettled(promises);
  await settled();
}

export async function selectText(selector, endOffset = null) {
  const range = document.createRange();
  let node;

  if (typeof selector === "string") {
    node = document.querySelector(selector);
  } else {
    node = selector;
  }

  range.selectNodeContents(node);

  if (endOffset) {
    range.setEnd(node, endOffset);
  }

  const selection = window.getSelection();
  selection.removeAllRanges();
  selection.addRange(range);

  await settled();
}

export function chromeTest(name, testCase) {
  if (navigator.userAgent.includes("Chrome")) {
    test(name, testCase);
  }
}

export function silenceConsoleErrorsMatching(substring) {
  const stub = sinon.stub(console, "error").callsFake((...args) => {
    if (typeof args[0] === "string" && args[0].includes(substring)) {
      return;
    }

    stub.wrappedMethod.apply(console, args);
  });

  return stub;
}

export function createFile(name, type = "image/png", blobData = null) {
  // the blob content doesn't matter at all, just want it to be random-ish
  blobData = blobData || (Math.random() + 1).toString(36).substring(2);
  const blob = new Blob([blobData]);
  const file = new File([blob], name, {
    type,
    lastModified: new Date().getTime(),
  });
  return file;
}

export async function paste(selector, text, otherClipboardData = {}) {
  const e = new Event("paste", { cancelable: true });
  e.clipboardData = deepMerge({ getData: () => text }, otherClipboardData);

  const element = typeof selector === "string" ? find(selector) : selector;

  element.dispatchEvent(e);

  await settled();
  return e;
}

export async function simulateKey(element, key) {
  if (typeof element === "string") {
    element = find(element);
  }

  if (key === "\b") {
    await triggerKeyEvent(element, "keydown", "Backspace");

    const pos = element.selectionStart;
    element.value = element.value.slice(0, pos - 1) + element.value.slice(pos);
    element.selectionStart = pos - 1;
    element.selectionEnd = pos - 1;

    await triggerKeyEvent(element, "keyup", "Backspace");
  } else if (key === "\t") {
    await triggerKeyEvent(element, "keydown", "Tab");
    await triggerKeyEvent(element, "keyup", "Tab");
  } else if (key === "\r") {
    await triggerKeyEvent(element, "keydown", "Enter");
    await triggerKeyEvent(element, "keyup", "Enter");
  } else {
    await typeIn(element, key, { delay: 0 });
  }
}

// Batches consecutive printable characters into a single `typeIn(..., { delay: 0 })`
// call so QUnit does not wait for full settlement between every keystroke. Callers
// that need intermediate settlement or `change` events between characters should
// make separate `simulateKey` / `simulateKeys` calls.
export async function simulateKeys(element, keys) {
  let buffer = "";

  for (let key of keys) {
    if (key === "\b" || key === "\t" || key === "\r") {
      if (buffer.length > 0) {
        await simulateKey(element, buffer);
        buffer = "";
      }
      await simulateKey(element, key);
    } else {
      buffer += key;
    }
  }

  if (buffer.length > 0) {
    await simulateKey(element, buffer);
  }
}

export const metaModifier = { [`${PLATFORM_KEY_MODIFIER}Key`]: true };

/**
 * Waits one animation frame, then for everything `settled` tracks.
 *
 * `settled` does not await frames, so work a browser schedules for the next frame (a coalesced
 * pointer move, a ResizeObserver report) has not landed when it returns. Await this between an
 * action and any assertion about work that arrives on the next frame.
 */
export async function settledAfterFrame() {
  await new Promise((resolve) => requestAnimationFrame(resolve));
  await settled();
}
