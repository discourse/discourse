import { tracked } from "@glimmer/tracking";
import { registerDestructor } from "@ember/destroyable";
import { trackedMap, trackedSet } from "@ember/reactive/collections";
import Service, { service } from "discourse/lib/service";
import escapeRegExp from "discourse/lib/escape-regexp";
import { disableImplicitInjections } from "discourse/lib/implicit-injections";
import {
  currentPanelKey,
  customPanels as panels,
} from "discourse/lib/sidebar/custom-sections";
import { getCollapsedSidebarSectionKey } from "discourse/lib/sidebar/helpers";
import {
  COMBINED_MODE,
  MAIN_PANEL,
  SEPARATED_MODE,
} from "discourse/lib/sidebar/panels";
import { applyValueTransformer } from "discourse/lib/transformer";

@disableImplicitInjections
export default class SidebarState extends Service {
  @service keyValueStore;
  @service router;

  @tracked mode = COMBINED_MODE;
  @tracked filter = "";
  @tracked isForcingSidebar = false;

  /** @type {string | null} */
  @tracked forcingSidebarPanel = null;

  panels = panels;
  activeExpandedSections = trackedSet();
  previousState = {};
  #collapsedSections = trackedMap();
  #hiders = trackedSet();
  #revealedLinks = new WeakMap();
  @tracked _requestedPanelKey = currentPanelKey;
  @tracked _displaySwitchPanelButtons = false;

  /**
   * The panel the sidebar shows. Routes and plugins ask for a panel, and the
   * `sidebar-panel` value transformer can show a different one instead.
   */
  get currentPanelKey() {
    return applyValueTransformer("sidebar-panel", this._requestedPanelKey, {
      requestedPanelKey: this._requestedPanelKey,
    });
  }

  set currentPanelKey(key) {
    this._requestedPanelKey = key;
  }

  // Combined mode and panel switching are both about the panel that was asked
  // for, so neither applies once a transformer shows another one.
  get #panelTransformed() {
    return this.currentPanelKey !== this._requestedPanelKey;
  }

  get displaySwitchPanelButtons() {
    return this._displaySwitchPanelButtons && !this.#panelTransformed;
  }

  get sidebarHidden() {
    return this.#hiders.size > 0;
  }

  get currentPanel() {
    return this.panels.find((panel) => panel.key === this.currentPanelKey);
  }

  get combinedMode() {
    return this.mode === COMBINED_MODE && !this.#panelTransformed;
  }

  get showMainPanel() {
    return this.currentPanelKey === MAIN_PANEL;
  }

  get sanitizedFilter() {
    return escapeRegExp(this.filter.toLowerCase().trim());
  }

  get canScrollDownToActiveLink() {
    return this.router.currentURL?.split(/[?#]/, 1)[0] !== "/";
  }

  resetLinkReveal(container) {
    this.#revealedLinks.delete(container);
  }

  shouldRevealLink(container, destination, { force = false, linkRoute } = {}) {
    let state = this.#revealedLinks.get(container);
    const route = this.router.currentRoute;
    const panel = this.currentPanelKey;

    if (
      !state ||
      state.route !== route ||
      state.panel !== panel ||
      state.mode !== this.mode ||
      state.filter !== this.filter
    ) {
      state = {
        route,
        panel,
        mode: this.mode,
        filter: this.filter,
        destinations: new Map(),
      };
      this.#revealedLinks.set(container, state);
    }

    const revealed = state.destinations.get(linkRoute) === destination;
    state.destinations.set(linkRoute, destination);
    return force || !revealed;
  }

  registerHider(ref) {
    this.#hiders.add(ref);

    registerDestructor(ref, () => {
      this.#hiders.delete(ref);
    });
  }

  setPanel(name) {
    if (this._requestedPanelKey) {
      this.setPreviousState();
    }
    this._requestedPanelKey = name;
    this.restorePreviousState();
  }

  setSeparatedMode() {
    this.mode = SEPARATED_MODE;
    this.showSwitchPanelButtons();
  }

  setCombinedMode() {
    this.mode = COMBINED_MODE;
    this._requestedPanelKey = MAIN_PANEL;
    this.hideSwitchPanelButtons();
  }

  showSwitchPanelButtons() {
    this._displaySwitchPanelButtons = true;
  }

  hideSwitchPanelButtons() {
    this._displaySwitchPanelButtons = false;
  }

  setPreviousState() {
    this.previousState[this._requestedPanelKey] = {
      mode: this.mode,
      displaySwitchPanelButtons: this._displaySwitchPanelButtons,
    };
  }

  isSectionCollapsed(sectionKey, collapsedByDefault = false) {
    const collapsed = this.#collapsedSections.get(sectionKey);
    if (collapsed !== undefined) {
      return collapsed;
    }

    const stored = this.keyValueStore.getItem(
      getCollapsedSidebarSectionKey(sectionKey)
    );
    return stored == null ? collapsedByDefault : stored === "true";
  }

  collapseSection(sectionKey) {
    const collapsedSidebarSectionKey =
      getCollapsedSidebarSectionKey(sectionKey);
    this.keyValueStore.setItem(collapsedSidebarSectionKey, true);
    this.#collapsedSections.set(sectionKey, true);
    // remove the section from the active expanded list if collapsed later
    this.activeExpandedSections.delete(sectionKey);
  }

  expandSection(sectionKey) {
    const collapsedSidebarSectionKey =
      getCollapsedSidebarSectionKey(sectionKey);
    this.keyValueStore.setItem(collapsedSidebarSectionKey, false);
    this.#collapsedSections.set(sectionKey, false);
    // remove the section from the active expanded list if expanded later
    this.activeExpandedSections.delete(sectionKey);
  }

  isCurrentPanel(panel) {
    return this.currentPanel.key === panel;
  }

  restorePreviousState() {
    const state = this.previousState[this._requestedPanelKey];
    if (!state) {
      return;
    }

    if (state.mode === SEPARATED_MODE) {
      this.setSeparatedMode();
    } else if (state.mode === COMBINED_MODE) {
      this.setCombinedMode();
    }

    if (state.displaySwitchPanelButtons) {
      this.showSwitchPanelButtons();
    } else {
      this.hideSwitchPanelButtons();
    }
  }

  clearFilter() {
    this.filter = "";
  }
}
