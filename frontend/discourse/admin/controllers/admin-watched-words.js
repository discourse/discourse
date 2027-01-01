import Controller from "@ember/controller";
import { action } from "@ember/object";
import { dependentKeyCompat } from "@ember/object/compat";
import { getOwner } from "@ember/owner";
import { service } from "@ember/service";
import AdminWatchedWordsActionNav from "discourse/admin/components/admin-watched-words-action-nav";
import WatchedWordsState from "discourse/admin/lib/watched-words-state";

export default class AdminWatchedWordsController extends Controller {
  @service capabilities;
  @service menu;

  state = new WatchedWordsState(getOwner(this));

  /** @type {HTMLElement | null} */
  menuTrigger = null;

  /** @type {string | null} */
  @dependentKeyCompat
  get filter() {
    return this.state.filter;
  }

  set filter(value) {
    this.state.filter = value;
  }

  get showMenuToggle() {
    return !this.capabilities.viewport.sm;
  }

  @action
  clearFilter() {
    this.filter = "";
  }

  @action
  registerMenuTrigger(element) {
    this.menuTrigger = element;
  }

  @action
  toggleMenu() {
    this.menu.show(this.menuTrigger, {
      identifier: "admin-watched-words-action-nav",
      component: AdminWatchedWordsActionNav,
      modalForMobile: true,
      data: {
        items: this.state.filteredWatchedWords,
      },
    });
  }
}
