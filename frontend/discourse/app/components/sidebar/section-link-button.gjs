import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DShortcut from "discourse/ui-kit/d-shortcut";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import SectionLabel from "./section-label.gjs";

const MORE_MENU = "sidebar-more-section";

export default class SidebarSectionLinkButton extends Component {
  @service menu;
  @service header;
  @service siteSettings;

  @action
  async handleClick() {
    const menuInstance = this.menu.getByIdentifier(MORE_MENU);

    await this.menu.close(menuInstance);

    if (this.args.toggleNavigationMenu) {
      this.args.toggleNavigationMenu();
    }

    if (this.siteSettings.navigation_menu === "header dropdown") {
      this.header.hamburgerVisible = false;
    }

    this.args.action();
  }

  <template>
    <div class="sidebar-section-link-wrapper">
      <DShortcut @keys={{@shortcut}} as |shortcut|>
        <button
          aria-keyshortcuts={{shortcut.aria}}
          class="sidebar-section-link sidebar-row --link-button"
          data-list-item-name={{or @name @text}}
          type="button"
          {{on "click" this.handleClick}}
        >
          <span class="sidebar-section-link-prefix icon">
            {{dIcon @icon}}
          </span>

          <SectionLabel>{{@text}}</SectionLabel>

          <shortcut.Kbd class="sidebar-section-link-shortcut" />
        </button>
      </DShortcut>
    </div>
  </template>
}
