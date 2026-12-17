import { tracked } from "@glimmer/tracking";

/**
 * Base class representing a sidebar section header interface.
 */
export default class BaseCustomSidebarPanel {
  @tracked sections = [];

  /**
   * @returns {boolean} Controls whether the panel is hidden, which means that
   * it will not show up in combined sidebar mode, and its switch button will
   * never show either.
   */
  get hidden() {
    return false;
  }

  /**
   * @returns {string} Identifier for sidebar panel
   */
  get key() {
    this.#notImplemented();
  }

  /**
   * @returns {string} Text for the switch button. Obsolete when panel is hidden.
   */
  get switchButtonLabel() {
    this.hidden || this.#notImplemented();
  }

  /**
   * @returns {string} Icon for the switch button. Obsolete when panel is hidden.
   */
  get switchButtonIcon() {
    this.hidden || this.#notImplemented();
  }

  /**
   * @returns {string} Default path to panel. Obsolete when panel is hidden.
   */
  get switchButtonDefaultUrl() {
    this.hidden || this.#notImplemented();
  }

  /**
   * @typedef {Object} MobileTab
   * @property {string} label Translated tab label.
   * @property {string} icon
   * @property {string} url The section's top level.
   * @property {boolean} [primary] Places the tab right after the forum's,
   * ahead of the others, which keeps it on the bar rather than under More
   * when the sections don't all fit.
   * @property {Object} [badgeComponent] Renders over the icon, for unread
   * counts and the like; it should render nothing when there is nothing new.
   * @property {(routeInfo: Object) => boolean} [ownsRoute] Whether a route
   * belongs to this tab's section, which highlights the tab. Other tabs are
   * asked before the forum's, so a section can claim pages the forum would,
   * like topics that are its own conversations; a route no tab owns leaves
   * none highlighted. `routeWithin` and `findRoute` from
   * `discourse/lib/mobile-tab-bar` help write it.
   * @property {(routeInfo: Object) => boolean} [isNestedRoute] Whether a
   * route sits below the section's top level. Tapping the active tab there
   * returns to the list the page was opened from, as does the back button the
   * header shows there.
   * @property {(routeInfo: Object) => boolean} [showsTitleInHeader] Whether a
   * nested route keeps its title in the header, beside the back button in
   * place of the logo, so a topic's title stays there however the page
   * scrolls. Defaults to true.
   * @property {Array<{label: string, icon: string, action: Function}>}
   * [createActions] Ways to start something new in the section, offered by
   * the bar's create button; they lead its menu while the section is current.
   */

  /**
   * Opts the panel into the mobile tab bar as a section of the site. Tapping
   * the tab goes to the section, whose top-level page should hold its
   * navigation: the bar's menu tab always opens the forum's menu.
   *
   * @returns {MobileTab|null} The tab, or null to stay out of the tab bar.
   */
  get mobileTab() {
    return null;
  }

  /**
   * @returns {boolean} Controls whether the panel will display a header
   */
  get displayHeader() {
    return false;
  }

  /**
   * Overrides the header's back link, for a panel that can be reached from
   * somewhere other than the forum.
   *
   * @returns {{href: string, label: string}|undefined} An href and an i18n key,
   * or undefined to leave the default "back to forum" link alone.
   */
  get backLink() {}

  get expandActiveSection() {
    return false;
  }

  /**
   * @returns {boolean} Controls whether the filter is shown.
   * Filter allows to remove sidebar links which does not match the filter phrase.
   */
  get filterable() {
    return false;
  }

  /**
   * How many links the panel must hold before its filter earns its place. A
   * short panel is quicker to read than to filter.
   *
   * @returns {number} Defaults to 0, showing the filter whenever `filterable`.
   */
  get filterableMinLinks() {
    return 0;
  }

  /**
   * @returns {boolean} Controls whether the search is shown.
   * Displays modal on click allowing searching for admin pages, site settings, themes, components and reports.
   */
  get searchable() {
    return false;
  }

  get scrollActiveLinkIntoView() {
    return false;
  }

  /** @returns {{title: string, description?: string | SafeString} | null} Message for an empty, unfiltered panel. */
  get emptyState() {
    return null;
  }

  /**
   * @param {string} filter filter applied
   *
   * @returns {string | SafeString} Description displayed when the applied filter has no results.
   * Use `trustHTML` from `@ember/template` to use HTML strings.
   */
  // eslint-disable-next-line no-unused-vars
  filterNoResultsDescription(filter) {
    return null;
  }

  /**
   * @returns {Function} Action when search input is clicked.
   */
  onSearchClick() {
    return null;
  }

  #notImplemented() {
    throw "not implemented";
  }
}
