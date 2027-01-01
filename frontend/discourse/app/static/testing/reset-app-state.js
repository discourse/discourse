import { resetInlineOneboxCache } from "pretty-text/inline-oneboxer";
import { resetCache as resetOneboxCache } from "pretty-text/oneboxer";
import { resetAdminDashboardSections } from "discourse/admin/lib/admin-dashboard-sections";
import { resetAdminReportRelatedItemsRenderers } from "discourse/admin/lib/admin-report-related-items";
import { _resetOutletLayoutsForTesting } from "discourse/blocks/block-outlet";
import { clearAboutPageActivities } from "discourse/components/about-page";
import { clearBulkDropdownButtons } from "discourse/components/bulk-select-topics-dropdown";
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
import { clearAdvancedSearchOptions } from "discourse/components/search-advanced-options";
import { resetItemSelectCallbacks } from "discourse/components/search-menu/results/assistant-item";
import { resetQuickSearchRandomTips } from "discourse/components/search-menu/results/random-quick-tip";
import { resetOnKeyUpCallbacks } from "discourse/components/search-menu/search-term";
import { resetNotificationsLimit as resetUserMenuNotificationsLimit } from "discourse/components/user-menu/notifications-list";
import { resetUserMenuProfileTabItems } from "discourse/components/user-menu/profile-tab-content";
import { resetFullPageSearchTypes } from "discourse/controllers/full-page-search";
import { resetCustomPostMessageCallbacks } from "discourse/controllers/topic";
import { resetBeforeLoadMoreCallbacks as resetBeforeLoadMoreNotificationsCallbacks } from "discourse/controllers/user-notifications";
import { resetCustomUserNavMessagesDropdownRows } from "discourse/controllers/user-private-messages";
import { clearExtraAttributes } from "discourse/data/extra-attributes";
import { clearHTMLCache } from "discourse/helpers/custom-html";
import { resetUsernameDecorators } from "discourse/helpers/decorate-username-selector";
import { resetBeforeAuthCompleteCallbacks } from "discourse/instance-initializers/auth-complete";
import { resetDragAdoptionForTesting } from "discourse/lib/-internals/drag-and-drop/native-drag-adoption";
import { resetEscapeLayersForTesting } from "discourse/lib/-internals/escape-layer";
import { resetAdminPluginConfigNav } from "discourse/lib/admin-plugin-config-nav";
import { clearPluginHeaderActionComponents } from "discourse/lib/admin-plugin-header-actions";
import { resetAdditionalReportModes } from "discourse/lib/admin-report-additional-modes";
import { resetAjax } from "discourse/lib/ajax";
import { resetFlair } from "discourse/lib/avatar-flair";
import {
  DEBUG_CALLBACK,
  debugHooks,
} from "discourse/lib/blocks/-internals/debug-hooks";
import { _resetBlockRegistryState } from "discourse/lib/blocks/-internals/registry/block";
import { _resetConditionRegistryState } from "discourse/lib/blocks/-internals/registry/condition";
import { _resetSourceNamespaceState } from "discourse/lib/blocks/-internals/registry/helpers";
import { _resetOutletRegistryState } from "discourse/lib/blocks/-internals/registry/outlet";
import { resetCategoryTagSearchCache } from "discourse/lib/category-tag-search";
import { rollbackAllPrepends } from "discourse/lib/class-prepend";
import { clearRegisteredCodeEditorLanguages } from "discourse/lib/code-editor-languages";
import { resetCommandCenterRegistry } from "discourse/lib/command-center/registry";
import { _clearRegisteredActions } from "discourse/lib/composer/actions-registry";
import { clearPopupMenuOptions } from "discourse/lib/composer/custom-popup-menu-options";
import { resetPluginRichEditorExtensions } from "discourse/lib/composer/rich-editor-extensions";
import { resetComposerPickerTabs } from "discourse/lib/composer-picker";
import { resetDeferredClassModifications } from "discourse/lib/deferred-class-modifications";
import { clearBacklog } from "discourse/lib/deprecated";
import { clearDesktopNotificationHandlers } from "discourse/lib/desktop-notifications";
import { clearRegisteredEditCategoryTabs } from "discourse/lib/edit-category-tabs";
import { resetElementClassLeasesForTesting } from "discourse/lib/element-class-lease";
import { resetFilterTypeSuggesters } from "discourse/lib/filter-suggestions";
import { restoreBaseUri } from "discourse/lib/get-url";
import { resetHashtagAutocompleteCache } from "discourse/lib/hashtag-autocomplete";
import { resetSeenHashtags } from "discourse/lib/hashtag-decorator";
import { cleanUpHashtagTypeClasses } from "discourse/lib/hashtag-type-registry";
import { resetHelperContext } from "discourse/lib/helpers";
import { reset as resetLinkLookup } from "discourse/lib/link-lookup";
import { resetMentions } from "discourse/lib/link-mentions";
import { resetEmojiSearchAliases } from "discourse/lib/load-emoji-search-aliases";
import { resetLoadedCss } from "discourse/lib/load-script";
import { resetMobile } from "discourse/lib/mobile";
import { resetMobileFooterTabDeclarations } from "discourse/lib/mobile-tab-bar";
import { resetModelExtensions } from "discourse/lib/model-extensions";
import { resetModelTransformers } from "discourse/lib/model-transformers";
import { resetNarrowDesktop } from "discourse/lib/narrow-desktop";
import { resetNotificationTypeRenderers } from "discourse/lib/notification-types-manager";
import { resetOnBeforeCategoryTypesChange } from "discourse/lib/on-before-category-types-change";
import { clearPluginApiContainers } from "discourse/lib/plugin-api";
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
import {
  resetCustomCategoryLockIcon,
  resetCustomCategorySectionLinkPrefix,
  resetCustomCountables,
} from "discourse/lib/sidebar/user/categories-section/category-section-link";
import { resetCustomTagSectionLinkPrefixIcons } from "discourse/lib/sidebar/user/tags-section/base-tag-section-link";
import { clearExtraSpriteSymbols } from "discourse/lib/svg-sprite-loader";
import { resetTagSourceCache } from "discourse/lib/tag-source";
import { resetSiteDirForTesting } from "discourse/lib/text-direction";
import { clearSettings as clearThemeSettings } from "discourse/lib/theme-settings-store";
import {
  resetHighestReadCache,
  setTopicList,
} from "discourse/lib/topic-list-tracker";
import { resetTransformers } from "discourse/lib/transformer";
import { clearRewrites } from "discourse/lib/url";
import { resetUserMenuTabs } from "discourse/lib/user-menu/tab";
import { clearPresenceCallbacks } from "discourse/lib/user-presence";
import { resetUserSearchCache } from "discourse/lib/user-search";
import { destroyUserStatuses } from "discourse/lib/user-status-on-autocomplete";
import Category, { resetCategoryCache } from "discourse/models/category";
import { resetComposerCustomizations } from "discourse/models/composer";
import { clearAuthMethods } from "discourse/models/login-method";
import { clearNavItems } from "discourse/models/nav-item";
import { clearAddedTrackedPostProperties } from "discourse/models/post";
import { resetLastEditNotificationClick } from "discourse/models/post-stream";
import Session from "discourse/models/session";
import Site from "discourse/models/site";
import {
  clearAddedTrackedTopicProperties,
  clearCustomLastUnreadUrlCallbacks,
} from "discourse/models/topic";
import User from "discourse/models/user";
import { enableCloaking } from "discourse/modifiers/post-stream-viewport-tracker";
import {
  clearResolverOptions,
  expireModuleTrieCache,
} from "discourse/resolver";
import { resetNotificationsLimit } from "discourse/routes/user-notifications";
import { clearCallbacks as clearSelectKitCallbacks } from "discourse/select-kit/lib/plugin-api";
import {
  resetInteractionModality,
  resetKeyboardEvidence,
} from "discourse/services/capabilities";
import { clearComposerSaveErrorCallback } from "discourse/services/composer";
import {
  clearDisabledDefaultKeyboardBindings,
  clearExtraKeyboardShortcutHelp,
} from "discourse/services/keyboard-shortcuts";
import { flushMap } from "discourse/services/store";
import { resetHtmlDecorators } from "discourse/ui-kit/d-decorated-html";
import { clearToolbarCallbacks } from "discourse/ui-kit/d-editor";
import { resetMultiSelectNotices } from "discourse/ui-kit/d-multi-select";
import { resetNativeSelectNotices } from "discourse/ui-kit/d-native-select";
import { resetDragSourcesForTesting } from "discourse/ui-kit/modifiers/d-drag-and-drop-source";
import { resetPointerDragForTesting } from "discourse/ui-kit/modifiers/d-pointer-drag";
import { resetSelectTextNotices } from "discourse/ui-kit/select/-internals/engine/select-texts";

export function cleanupCssGeneratorTags() {
  document.querySelector("style#category-color-css-generator")?.remove();
  document.querySelector("style#category-badge-css-generator")?.remove();
  document.querySelector("style#hashtag-css-generator")?.remove();
  document.querySelector("style#current-user-mention-css")?.remove();
}

export function resetBlockRegistry() {
  _resetBlockRegistryState();
  _resetOutletRegistryState();
  _resetConditionRegistryState();
  _resetSourceNamespaceState();

  for (const key of Object.values(DEBUG_CALLBACK)) {
    debugHooks.setCallback(key, null);
  }
}

export function resetAppState({ resetSingletons = true } = {}) {
  User.resetCurrent();
  resetMobile();
  resetEscapeLayersForTesting();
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
  cleanupCssGeneratorTags();
  resetBeforeAuthCompleteCallbacks();
  clearPopupMenuOptions();
  resetComposerPickerTabs();
  clearAdditionalAdminSidebarSectionLinks();
  resetAdminPluginConfigNav();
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
  resetHtmlDecorators();
  resetCustomUserNavMessagesDropdownRows();
  _resetOutletLayoutsForTesting();
  resetBlockRegistry();
  resetDragAdoptionForTesting();
  resetDragSourcesForTesting();
  resetPointerDragForTesting();
  resetElementClassLeasesForTesting();
  resetFilterTypeSuggesters();
  clearBacklog();
  resetCommandCenterRegistry();

  if (resetSingletons) {
    resetKeyboardEvidence();
    resetNarrowDesktop();
    Category.clearAsyncHierarchicalSearchCache();
    expireModuleTrieCache();
    clearCustomLastUnreadUrlCallbacks();
    clearBulkDropdownButtons();
    clearAdvancedSearchOptions();
    resetSiteDirForTesting();
    resetFlair();
    clearExtraSpriteSymbols();
    resetCustomCountables();
    resetCustomCategoryLockIcon();
    resetCustomCategorySectionLinkPrefix();
    resetCustomTagSectionLinkPrefixIcons();
    resetNotificationsLimit();
    resetUserMenuNotificationsLimit();
    resetBeforeLoadMoreNotificationsCallbacks();
    resetEmojiSearchAliases();
    resetHashtagAutocompleteCache();
    resetSeenHashtags();
    resetFullPageSearchTypes();
    resetLoadedCss();
    clearPluginApiContainers();
    resetAjax();
    enableCloaking();
    resetPluginRichEditorExtensions();
    Site.resetCurrent();
    Session.resetCurrent();
    PreloadStore.reset();
    flushMap();
    clearExtraAttributes();
    resetCategoryCache();
    resetHelperContext();
    clearThemeSettings();
  }
}
