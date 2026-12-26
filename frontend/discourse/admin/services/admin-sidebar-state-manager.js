import Service, { service } from "@ember/service";
import AdminSearchModal from "discourse/admin/components/modal/admin-search";
import { uniqueItemsFromArray } from "discourse/lib/array-tools";
import scrollLock from "discourse/lib/scroll-lock";
import { ADMIN_PANEL, MAIN_PANEL } from "discourse/lib/sidebar/panels";

export default class AdminSidebarStateManager extends Service {
  @service commandCenter;
  @service currentUser;
  @service header;
  @service modal;
  @service sidebarState;

  keywords = {};

  get modals() {
    return { adminSearch: AdminSearchModal };
  }

  // Today's admin search only answers admins.
  get canSearch() {
    return this.commandCenter.enabled || this.currentUser.admin;
  }

  get searchOpen() {
    return this.commandCenter.enabled
      ? this.commandCenter.isOpen
      : this.modal.activeModal?.component === AdminSearchModal;
  }

  // The admin's search: in the command center once that's on.
  toggleSearch() {
    if (this.commandCenter.enabled) {
      return this.commandCenter.toggle({ scope: "admin" });
    }
    return this.searchOpen
      ? this.modal.close()
      : this.modal.show(AdminSearchModal);
  }

  setLinkKeywords(link_name, keywords) {
    if (!this.keywords[link_name]) {
      this.keywords[link_name] = {
        navigation: keywords.map((keyword) => keyword.toLowerCase()),
      };
      return;
    }

    this.keywords[link_name].navigation = uniqueItemsFromArray(
      this.keywords[link_name].navigation.concat(
        keywords.map((keyword) => keyword.toLowerCase())
      )
    );
  }

  maybeForceAdminSidebar(opts = {}) {
    opts.onlyIfAlreadyActive ??= true;

    const isAdminSidebarActive =
      this.sidebarState.currentPanel?.key === ADMIN_PANEL;

    if (!opts.onlyIfAlreadyActive) {
      return this.#forceAdminSidebar();
    }

    if (isAdminSidebarActive) {
      return this.#forceAdminSidebar();
    } else {
      this.sidebarState.isForcingSidebar = false;
      return false;
    }
  }

  stopForcingAdminSidebar() {
    this.sidebarState.setPanel(MAIN_PANEL);
    this.sidebarState.isForcingSidebar = false;
    this.sidebarState.forcingSidebarPanel = null;
  }

  #forceAdminSidebar() {
    this.sidebarState.setPanel(ADMIN_PANEL);
    this.sidebarState.setSeparatedMode();
    this.sidebarState.hideSwitchPanelButtons();
    this.sidebarState.isForcingSidebar = true;
    this.sidebarState.forcingSidebarPanel = ADMIN_PANEL;

    // we may navigate to admin from the header dropdown
    // and when we do, we have to close it
    if (this.sidebarState.sidebarHidden) {
      this.header.hamburgerVisible = false;
      scrollLock(false);
    }

    return true;
  }
}
