import Component from "@glimmer/component";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import SectionLabel from "./section-label.gjs";

const MORE_MENU = "sidebar-more-section";

export default class SidebarSectionLinkButton extends Component {
  @service menu;
  @service header;
  @service siteSettings;

  @action
  handleClick() {
    const menuInstance = this.menu.getByIdentifier(MORE_MENU);

    this.args.action();

    this.menu.close(menuInstance);

    if (this.args.toggleNavigationMenu) {
      this.args.toggleNavigationMenu();
    }

    if (this.siteSettings.navigation_menu === "header dropdown") {
      this.header.hamburgerVisible = false;
    }
  }

  <template>
    <div class="sidebar-section-link-wrapper" role={{if @role "none"}}>
      <button
        class="sidebar-section-link sidebar-row --link-button"
        data-list-item-name={{@text}}
        role={{@role}}
        type="button"
        {{on "click" this.handleClick}}
      >
        <span class="sidebar-section-link-prefix icon">
          {{dIcon @icon}}
        </span>

        <SectionLabel>{{@text}}</SectionLabel>
      </button>
    </div>
  </template>
}
