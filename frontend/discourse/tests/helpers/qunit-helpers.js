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
import { resetInlineOneboxCache } from "pretty-text/inline-oneboxer";
import { resetCache as resetOneboxCache } from "pretty-text/oneboxer";
import QUnit, { module, test } from "qunit";
import sinon from "sinon";
import { resetAdminDashboardSections } from "discourse/admin/lib/admin-dashboard-sections";
import { resetAdminFeatures } from "discourse/admin/lib/admin-ia-plugin-features";
import { resetAdminIaRouter } from "discourse/admin/lib/admin-ia-routes";
import { resetAdminRedirects } from "discourse/admin/lib/admin-redirects";
import { resetAdminReportRelatedItemsRenderers } from "discourse/admin/lib/admin-report-related-items";
import { _resetOutletLayoutsForTesting } from "discourse/blocks/block-outlet";
import { disableA11yLiveRegionDelaysInTests } from "discourse/components/a11y/live-regions";
import { clearAboutPageActivities } from "discourse/components/about-page";
import { resetCardClickListenerSelector } from "discourse/components/card-contents-base";
import {
  cleanUpComposerUploadHandler,
  cleanUpComposerUploadMarkdownResolver,
  cleanUpComposerUploadPreProcessor,
} from "discourse/components/composer-editor";
import { resetComposerMessagesCache } from "discourse/components/composer-messages";
import { clearPluginDocumentTitleCounters } from "discourse/components/d-document";
import { clearExtraHeaderButtons as clearExtraGlimmerHeaderButtons } from "discourse/components/header";
import { clearExtraHeaderIcons as clearExtraGlimmerHeaderIcons } from "discourse/components/header/icons";
import { clearRegisteredTabs } from "discourse/components/more-topics";
import { resetGroupPostSmallActionCodes } from "discourse/components/post/small-action";
import { resetItemSelectCallbacks } from "discourse/components/search-menu/results/assistant-item";
import { resetQuickSearchRandomTips } from "discourse/components/search-menu/results/random-quick-tip";
import { resetOnKeyUpCallbacks } from "discourse/components/search-menu/search-term";
import { resetUserMenuProfileTabItems } from "discourse/components/user-menu/profile-tab-content";
import { resetCustomPostMessageCallbacks } from "discourse/controllers/topic";
import { resetCustomUserNavMessagesDropdownRows } from "discourse/controllers/user-private-messages";
import { clearHTMLCache } from "discourse/helpers/custom-html";
import { resetUsernameDecorators } from "discourse/helpers/decorate-username-selector";
import { resetBeforeAuthCompleteCallbacks } from "discourse/instance-initializers/auth-complete";
import { resetDragAdoptionForTesting } from "discourse/lib/-internals/drag-and-drop/native-drag-adoption";
import { resetEscapeLayersForTesting } from "discourse/lib/-internals/escape-layer";
import { resetAdminFeatureTabComponents } from "discourse/lib/admin-feature-tab-components";
import { resetAdminPluginConfigNav } from "discourse/lib/admin-plugin-config-nav";
import { clearPluginHeaderActionComponents } from "discourse/lib/admin-plugin-header-actions";
import { resetAdditionalReportModes } from "discourse/lib/admin-report-additional-modes";
import { resetCategoryTagSearchCache } from "discourse/lib/category-tag-search";
import { rollbackAllPrepends } from "discourse/lib/class-prepend";
import { clearRegisteredCodeEditorLanguages } from "discourse/lib/code-editor-languages";
import { resetCommandCenterRegistry } from "discourse/lib/command-center/registry";
import { _clearRegisteredActions } from "discourse/lib/composer/actions-registry";
import { clearPopupMenuOptions } from "discourse/lib/composer/custom-popup-menu-options";
import { resetComposerPickerTabs } from "discourse/lib/composer-picker";
import { resetDeferredClassModifications } from "discourse/lib/deferred-class-modifications";
import { clearBacklog } from "discourse/lib/deprecated";
import { clearDesktopNotificationHandlers } from "discourse/lib/desktop-notifications";
import { visible as isVisible } from "discourse/lib/dom-utils";
import { clearRegisteredEditCategoryTabs } from "discourse/lib/edit-category-tabs";
import { resetElementClassLeasesForTesting } from "discourse/lib/element-class-lease";
import { resetFilterTypeSuggesters } from "discourse/lib/filter-suggestions";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import { restoreBaseUri } from "discourse/lib/get-url";
import { cleanUpHashtagTypeClasses } from "discourse/lib/hashtag-type-registry";
import { reset as resetLinkLookup } from "discourse/lib/link-lookup";
import { resetMentions } from "discourse/lib/link-mentions";
import { forceMobile, resetMobile } from "discourse/lib/mobile";
import { resetMobileFooterTabDeclarations } from "discourse/lib/mobile-tab-bar";
import { resetModelExtensions } from "discourse/lib/model-extensions";
import { resetModelTransformers } from "discourse/lib/model-transformers";
import { resetNotificationTypeRenderers } from "discourse/lib/notification-types-manager";
import { cloneJSON, deepMerge } from "discourse/lib/object";
import { resetOnBeforeCategoryTypesChange } from "discourse/lib/on-before-category-types-change";
import {
  clearCache as clearOutletCache,
  resetExtraComponents,
} from "discourse/lib/plugin-connectors";
import PreloadStore from "discourse/lib/preload-store";
import { clearTopicFooterButtons } from "discourse/lib/register-topic-footer-button";
import { clearTopicFooterDropdowns } from "discourse/lib/register-topic-footer-dropdown";
import { clearTagsHtmlCallbacks } from "discourse/lib/render-tags";
import { resetLogSearchLinkClickedCallbacks } from "discourse/lib/search";
import { resetSelectKitLegacyRenderNotices } from "discourse/lib/select-kit-modify-class-deprecation";
import { resetRetiredSelectKitRenderNotices } from "discourse/lib/select-kit-retired-families";
import { clearAdditionalAdminSidebarSectionLinks } from "discourse/lib/sidebar/admin-sidebar";
import { resetDefaultSectionLinks as resetTopicsSectionLinks } from "discourse/lib/sidebar/custom-community-section-links";
import { resetSidebarPanels } from "discourse/lib/sidebar/custom-sections";
import { resetTagSourceCache } from "discourse/lib/tag-source";
import {
  resetHighestReadCache,
  setTopicList,
} from "discourse/lib/topic-list-tracker";
import { resetTransformers } from "discourse/lib/transformer";
import { clearRewrites } from "discourse/lib/url";
import { resetUserMenuTabs } from "discourse/lib/user-menu/tab";
import {
  clearPresenceCallbacks,
  setTestPresence,
} from "discourse/lib/user-presence";
import { resetUserSearchCache } from "discourse/lib/user-search";
import { destroyUserStatuses } from "discourse/lib/user-status-on-autocomplete";
import Category from "discourse/models/category";
import { resetComposerCustomizations } from "discourse/models/composer";
import { clearAuthMethods } from "discourse/models/login-method";
import { clearNavItems } from "discourse/models/nav-item";
import { clearAddedTrackedPostProperties } from "discourse/models/post";
import { resetLastEditNotificationClick } from "discourse/models/post-stream";
import Site from "discourse/models/site";
import { clearAddedTrackedTopicProperties } from "discourse/models/topic";
import User from "discourse/models/user";
import { clearResolverOptions } from "discourse/resolver";
import { clearCallbacks as clearSelectKitCallbacks } from "discourse/select-kit/lib/plugin-api";
import { enableClearA11yAnnouncementsInTests } from "discourse/services/a11y";
import {
  noteKeyboardEvidence,
  resetInteractionModality,
} from "discourse/services/capabilities";
import { clearComposerSaveErrorCallback } from "discourse/services/composer";
import {
  clearDisabledDefaultKeyboardBindings,
  clearExtraKeyboardShortcutHelp,
  PLATFORM_KEY_MODIFIER,
} from "discourse/services/keyboard-shortcuts";
import { resetAdminProviderCache } from "discourse/static/command-center/providers/admin-provider";
import { resetEngine as resetProsemirrorEngine } from "discourse/static/prosemirror/lib/markdown-it";
import sessionFixtures from "discourse/tests/fixtures/session-fixtures";
import siteFixtures from "discourse/tests/fixtures/site-fixtures";
import {
  resetBlockRegistryForTesting,
  resetDebugCallbacks,
} from "discourse/tests/helpers/block-testing";
import {
  currentSettings,
  mergeSettings,
} from "discourse/tests/helpers/site-settings";
import { resetDragAndDropForTesting } from "discourse/tests/helpers/ui-kit/drag-and-drop-helper";
import { resetHtmlDecorators } from "discourse/ui-kit/d-decorated-html";
import { clearToolbarCallbacks } from "discourse/ui-kit/d-editor";
import { resetMultiSelectNotices } from "discourse/ui-kit/d-multi-select";
import { resetNativeSelectNotices } from "discourse/ui-kit/d-native-select";
import { resetDragSourcesForTesting } from "discourse/ui-kit/modifiers/d-drag-and-drop-source";
import { resetPointerDragForTesting } from "discourse/ui-kit/modifiers/d-pointer-drag";
import { resetSelectTextNotices } from "discourse/ui-kit/select/-internals/engine/select-texts";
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

  User.resetCurrent();
  resetMobile();
  resetEscapeLayersForTesting();
  noteKeyboardEvidence();
  resetInteractionModality();
  resetAdditionalReportModes();
  resetAdminReportRelatedItemsRenderers();
  resetAdminDashboardSections();
  resetDeferredClassModifications();
  resetSelectKitLegacyRenderNotices();
  resetMultiSelectNotices();
  resetNativeSelectNotices();
  resetSelectTextNotices();
  resetExtraComponents();
  clearOutletCache();
  clearHTMLCache();
  clearRewrites();
  resetUsernameDecorators();
  resetOneboxCache();
  resetInlineOneboxCache();
  resetCustomPostMessageCallbacks();
  resetUserSearchCache();
  resetCategoryTagSearchCache();
  resetTagSourceCache();
  Category.clearAsyncSearchCache();
  destroyUserStatuses();
  resetHighestReadCache();
  resetCardClickListenerSelector();
  resetComposerCustomizations();
  clearComposerSaveErrorCallback();
  resetQuickSearchRandomTips();
  resetUserMenuProfileTabItems();
  clearExtraKeyboardShortcutHelp();
  clearDisabledDefaultKeyboardBindings();
  clearNavItems();
  setTopicList(null);
  _clearRegisteredActions();
  cleanUpComposerUploadHandler();
  cleanUpComposerUploadMarkdownResolver();
  cleanUpComposerUploadPreProcessor();
  resetComposerMessagesCache();
  clearTopicFooterDropdowns();
  clearTopicFooterButtons();
  clearDesktopNotificationHandlers();
  clearPluginDocumentTitleCounters();
  cleanUpHashtagTypeClasses();
  clearRegisteredCodeEditorLanguages();
  resetLastEditNotificationClick();
  clearAuthMethods();
  setTestPresence(true);
  clearPresenceCallbacks();
  restoreBaseUri();
  resetTopicsSectionLinks();
  clearResolverOptions();
  clearTagsHtmlCallbacks();
  clearToolbarCallbacks();
  resetNotificationTypeRenderers();
  resetSidebarPanels();
  resetMobileFooterTabDeclarations();
  clearExtraGlimmerHeaderIcons();
  clearExtraGlimmerHeaderButtons();
  resetOnKeyUpCallbacks();
  resetLogSearchLinkClickedCallbacks();
  resetItemSelectCallbacks();
  resetUserMenuTabs();
  resetLinkLookup();
  resetModelExtensions();
  resetModelTransformers();
  resetMentions();
  resetProsemirrorEngine();
  cleanupTemporaryModuleRegistrations();
  cleanupCssGeneratorTags();
  resetBeforeAuthCompleteCallbacks();
  clearPopupMenuOptions();
  resetComposerPickerTabs();
  clearAdditionalAdminSidebarSectionLinks();
  resetAdminFeatures();
  resetAdminIaRouter();
  resetAdminRedirects();
  resetAdminPluginConfigNav();
  resetAdminFeatureTabComponents();
  resetTransformers();
  clearSelectKitCallbacks();
  rollbackAllPrepends();
  resetRetiredSelectKitRenderNotices();
  clearAboutPageActivities();
  clearPluginHeaderActionComponents();
  clearRegisteredTabs();
  clearRegisteredEditCategoryTabs();
  resetOnBeforeCategoryTypesChange();
  clearAddedTrackedPostProperties();
  clearAddedTrackedTopicProperties();
  resetGroupPostSmallActionCodes();
  enableClearA11yAnnouncementsInTests();
  disableA11yLiveRegionDelaysInTests();
  resetHtmlDecorators();
  resetCustomUserNavMessagesDropdownRows();
  _resetOutletLayoutsForTesting();
  resetBlockRegistryForTesting();
  resetDebugCallbacks();
  resetDragAndDropForTesting();
  // Run after the drag reset so any active drag releases its own adoption. This
  // only has to force-release a registration for a drag that never started.
  resetDragAdoptionForTesting();
  resetDragSourcesForTesting();
  resetPointerDragForTesting();
  resetElementClassLeasesForTesting();
  resetFilterTypeSuggesters();
  clearBacklog();
  resetAdminProviderCache();
  resetCommandCenterRegistry();
}

function cleanupCssGeneratorTags() {
  document.querySelector("style#category-color-css-generator")?.remove();
  document.querySelector("style#category-badge-css-generator")?.remove();
  document.querySelector("style#hashtag-css-generator")?.remove();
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
