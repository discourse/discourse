import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";
import { bind } from "discourse/lib/decorators";
import { disableImplicitInjections } from "discourse/lib/implicit-injections";
import {
  AUTOMATIC_MOBILE_FOOTER_TABS,
  mobileFooterTabDeclarations,
} from "discourse/lib/mobile-tab-bar";
import scrollLock from "discourse/lib/scroll-lock";
import { scrollTop } from "discourse/lib/scroll-top";
import { ADMIN_PANEL, MAIN_PANEL } from "discourse/lib/sidebar/panels";
import DiscourseURL from "discourse/lib/url";
import { postRNWebviewMessage, splitString } from "discourse/lib/utilities";
import { i18n } from "discourse-i18n";

const LOADING_ROUTE = /(^|[._-])loading$/;

const MAX_TABS = 4;
const USER_DRAFTS_CHANGED_EVENT = "user-drafts:changed";

function tabPriority({ key, primary }) {
  if (key === MAIN_PANEL) {
    return 0;
  }
  if (key === ADMIN_PANEL) {
    return 3;
  }
  return primary ? 1 : 2;
}

/** Remembers navigation within sidebar panels that provide a `mobileTab`. */
@disableImplicitInjections
export default class MobileTabBar extends Service {
  @service appEvents;
  @service currentUser;
  @service header;
  @service routeHistory;
  @service router;
  @service sidebarState;
  @service site;
  @service siteSettings;

  /** The section the current page belongs to, if any. */
  @tracked sectionTabKey = MAIN_PANEL;

  @tracked draftCount = this.currentUser?.draft_count ?? 0;

  /**
   * Where the current page renders its footer navigation with
   * `in-element`. Null while the bar is hidden.
   *
   * @type {HTMLElement|null}
   */
  @tracked viewsSlot = null;

  // Kept up to date while the bar is off too, as resizing into the mobile
  // view turns it on without a route change
  #nestedPage = tracked(false);
  #titledPage = tracked(false);
  #lastURLs = new Map();
  #parentURLs = new Map();

  init() {
    super.init(...arguments);
    this.router.on("routeDidChange", this.routeDidChange);
    this.appEvents.on(USER_DRAFTS_CHANGED_EVENT, this, this.#updateDraftCount);

    if (this.router.currentRoute) {
      this.routeDidChange();
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.router.off("routeDidChange", this.routeDidChange);
    this.appEvents.off(USER_DRAFTS_CHANGED_EVENT, this, this.#updateDraftCount);
  }

  /** Whether the tab bar stands in for the header's menu on this page view. */
  get enabled() {
    return (
      this.siteSettings.mobile_footer_navigation &&
      this.site.mobileView &&
      // Visitors to a private site have only the login page to see
      (!!this.currentUser || !this.siteSettings.login_required)
    );
  }

  /** Whether the current page sits below its section's top level. */
  get isNestedPage() {
    return this.enabled && this.#nestedPage.value;
  }

  /** Whether the current page puts its own title in the header. */
  get isTitledPage() {
    return this.enabled && this.#titledPage.value;
  }

  /** @returns {Array<Object>} The sections in navigation order. */
  get tabs() {
    return this.sidebarState.panels
      .map((panel) => {
        const tab = panel.mobileTab;
        return tab && { ...tab, key: panel.key };
      })
      .filter(Boolean)
      .sort((a, b) => tabPriority(a) - tabPriority(b));
  }

  get tabChoices() {
    return mobileFooterTabDeclarations()
      .sort((a, b) => tabPriority(a) - tabPriority(b))
      .map(({ key, label }) => ({ id: key, name: i18n(label) }));
  }

  /** @returns {Array<Object>} The tabs shown on the bar itself. */
  get barTabs() {
    return this.tabLayout.barTabs;
  }

  /** @returns {Array<Object>} The tabs gathered under the bar's More tab. */
  get moreTabs() {
    return this.tabLayout.moreTabs;
  }

  get tabLayout() {
    const registeredTabs = this.tabs;
    const configuredKeys = this.#configuredKeys;
    const tabsByKey = new Map(registeredTabs.map((tab) => [tab.key, tab]));
    const tabs = configuredKeys
      ? [...configuredKeys].map((key) => tabsByKey.get(key)).filter(Boolean)
      : registeredTabs;
    const visibleCount = tabs.length > MAX_TABS ? MAX_TABS - 1 : tabs.length;
    const onlyTopics = tabs.length === 1 && tabs[0].key === MAIN_PANEL;

    return {
      barTabs: onlyTopics ? [] : tabs.slice(0, visibleCount),
      moreTabs: tabs.slice(visibleCount),
    };
  }

  /** Whether the current section is one gathered under More. */
  get isMoreActive() {
    return this.moreTabs.some((tab) => this.isActive(tab));
  }

  get hasActiveTab() {
    return this.hasTab(this.sectionTabKey);
  }

  /**
   * @returns {Array<{label: string, icon: string, action: Function}>} Every
   * way to start something new, the current section's first, then drafts.
   */
  get createActions() {
    const tabs = this.tabs;
    const current = tabs.filter((tab) => tab.key === this.sectionTabKey);
    const others = tabs.filter((tab) => tab.key !== this.sectionTabKey);
    const actions = [...current, ...others].flatMap(
      (tab) => tab.createActions || []
    );

    if (this.draftCount > 0) {
      actions.push({
        label: i18n("mobile_tab_bar.drafts", { count: this.draftCount }),
        icon: "pencil",
        action: () =>
          this.router.transitionTo("userActivity.drafts", this.currentUser),
      });
    }

    return actions;
  }

  get isMenuOpen() {
    return this.header.hamburgerVisible;
  }

  get openMenuPanelKey() {
    return this.isMenuOpen ? this.sidebarState.currentPanelKey : null;
  }

  get #configuredKeys() {
    const setting = this.siteSettings.mobile_footer_navigation_tabs;
    return setting == null || setting === AUTOMATIC_MOBILE_FOOTER_TABS
      ? null
      : new Set(splitString(setting, "|"));
  }

  hasTab(key) {
    const { barTabs, moreTabs } = this.tabLayout;
    return [...barTabs, ...moreTabs].some((tab) => tab.key === key);
  }

  /**
   * @param {Object} tab A tab from `tabs`.
   * @returns {boolean} Whether the tab is the current section.
   */
  @bind
  isActive(tab) {
    return tab.key === this.sectionTabKey;
  }

  /**
   * The forum's menu leaves out links to sections that have their own tab.
   *
   * @param {Object} link A sidebar section link.
   * @returns {boolean} Whether the link leads into a section other than the
   * forum that has a tab of its own.
   */
  @bind
  leadsToSectionTab(link) {
    let routeInfo;

    try {
      const models = link.models ?? (link.model ? [link.model] : []);
      // Links built from the admin-edited section keep their URL as `value`
      const url =
        link.href ??
        (link.route
          ? this.router.urlFor(link.route, ...models, {
              queryParams: link.query ?? {},
            })
          : link.value);
      routeInfo = this.router.recognize(url);
    } catch {
      return false;
    }

    if (!routeInfo) {
      return false;
    }

    const configuredKeys = this.#configuredKeys;
    return this.tabs.some(
      (tab) =>
        tab.key !== MAIN_PANEL &&
        (!configuredKeys || configuredKeys.has(tab.key)) &&
        tab.ownsRoute?.(routeInfo)
    );
  }

  @bind
  routeDidChange() {
    const route = this.router.currentRoute;

    if (
      !this.siteSettings.mobile_footer_navigation ||
      !route ||
      LOADING_ROUTE.test(route.name)
    ) {
      return;
    }

    const owner = this.#ownerOf(route);

    // Pages of their own, like search or profiles, sit outside every section,
    // so each tab still returns to where its section was left
    if (!owner) {
      this.sectionTabKey = null;
      this.#nestedPage.value = false;
      this.#titledPage.value = false;
      return;
    }

    this.sectionTabKey = owner.key;

    const url = this.router.currentURL;
    const tab = this.#tab(this.sectionTabKey);
    const nested = !!tab?.isNestedRoute?.(route);
    this.#nestedPage.value = nested;
    this.#titledPage.value =
      nested && (tab?.showsTitleInHeader?.(route) ?? true);
    this.#lastURLs.set(this.sectionTabKey, url);

    if (!nested) {
      this.#parentURLs.set(this.sectionTabKey, url);
    }
  }

  /**
   * Goes to where the user last was in the tab's section. On the current
   * section, climbs a level instead: back to the list, then the section's
   * top level, then the top of the page.
   *
   * @param {string} key
   */
  @bind
  selectTab(key) {
    this.closeMenu();

    const tab = this.#tab(key);
    if (key !== this.sectionTabKey) {
      DiscourseURL.routeTo(this.#lastURLs.get(key) || tab.url);
    } else if (this.isNestedPage) {
      this.#returnToList(tab);
    } else if (this.router.currentURL !== tab.url) {
      DiscourseURL.routeTo(tab.url);
    } else {
      scrollTop();
    }
  }

  /** Returns from a nested page to the list it was opened from. */
  @bind
  goBack() {
    this.#returnToList(this.#tab(this.sectionTabKey));
  }

  @bind
  returnToHub() {
    this.closeMenu();
    postRNWebviewMessage("dismiss", true);
  }

  @bind
  toggleMenu(panelKey = MAIN_PANEL) {
    if (this.openMenuPanelKey === panelKey) {
      this.closeMenu();
      return;
    }

    this.sidebarState.setPanel(panelKey);
    this.sidebarState.setSeparatedMode();
    this.sidebarState.hideSwitchPanelButtons();
    this.header.userVisible = false;
    this.#setMenuVisible(true);
  }

  @bind
  closeMenu() {
    this.#setMenuVisible(false);
  }

  #updateDraftCount() {
    this.draftCount = this.currentUser?.draft_count ?? 0;
  }

  // Other sections claim pages within the forum's, like topics that are
  // their own conversations, so they're asked before the forum
  #ownerOf(route) {
    const owns = (tab) => tab.ownsRoute?.(route);
    const tabs = this.tabs;

    return (
      tabs.find((tab) => tab.key !== MAIN_PANEL && owns(tab)) ??
      tabs.find((tab) => tab.key === MAIN_PANEL && owns(tab))
    );
  }

  #tab(key) {
    return this.tabs.find((tab) => tab.key === key);
  }

  // Stepping back through history keeps the list's scroll position
  #returnToList(tab) {
    const parent = this.#parentURLs.get(tab.key) || tab.url;

    if (this.routeHistory.lastURL === parent) {
      window.history.back();
    } else {
      DiscourseURL.routeTo(parent);
    }
  }

  #setMenuVisible(visible) {
    this.header.hamburgerVisible = visible;
    scrollLock(visible);
  }
}
