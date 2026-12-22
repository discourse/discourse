import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import DMenu from "discourse/float-kit/components/d-menu";
import type DMenuInstance from "discourse/float-kit/lib/d-menu-instance";
import type Site from "discourse/models/site";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import {
  DangerActionListItem,
  DangerButton,
  DefaultActionListItem,
  DefaultButton,
  type DPageActions,
  PrimaryButton,
  WrappedActionListItem,
  WrappedButton,
} from "discourse/ui-kit/d-page-action-button";
import { i18n } from "discourse-i18n";

interface DPageActionsBarSignature {
  Args: {
    /** The identifier of the mobile menu. */
    identifier: string;

    /**
     * How the actions show on mobile:
     * - `menu`: two or more collapse into a menu, a single one stays a button
     * - `icons`: buttons with an icon show only the icon
     * - `buttons`: as on desktop
     */
    mobile: "menu" | "icons" | "buttons";

    /** The class of the menu's list. */
    menuClass?: string;
  };

  Element: HTMLDivElement;

  Blocks: {
    default: [actions: DPageActions];
  };
}

/**
 * The actions of a page header or subheader. A menu never holds a single
 * action: on mobile, a lone action stays a button.
 */
export default class DPageActionsBar extends Component<DPageActionsBarSignature> {
  @service declare site: Site;

  @tracked collapsed = false;

  countActions = modifier((element: HTMLElement) => {
    if (this.args.mobile !== "menu" || !this.site.mobileView) {
      return;
    }

    schedule("afterRender", () => {
      if (element.isConnected && element.children.length > 1) {
        this.collapsed = true;
      }
    });
  });

  #menu?: DMenuInstance;

  get iconsOnly() {
    return this.args.mobile === "icons" && this.site.mobileView;
  }

  @action
  async closeMenu() {
    await this.#menu?.close();
  }

  @action
  registerMenu(menu: DMenuInstance) {
    this.#menu = menu;
  }

  <template>
    {{#if this.collapsed}}
      <div ...attributes>
        <DMenu
          class="btn-small btn-default"
          @icon="ellipsis-vertical"
          @identifier={{@identifier}}
          @onRegisterApi={{this.registerMenu}}
          @title={{i18n "more_options"}}
        >
          <:content>
            <DDropdownMenu class={{@menuClass}}>
              {{yield
                (hash
                  Primary=(component
                    DefaultActionListItem closeMenu=this.closeMenu
                  )
                  Default=(component
                    DefaultActionListItem closeMenu=this.closeMenu
                  )
                  Danger=(component
                    DangerActionListItem closeMenu=this.closeMenu
                  )
                  Wrapped=WrappedActionListItem
                )
              }}
            </DDropdownMenu>
          </:content>
        </DMenu>
      </div>
    {{else}}
      <div
        class={{if this.iconsOnly "--icons-only"}}
        ...attributes
        {{this.countActions}}
      >
        {{yield
          (hash
            Primary=(component PrimaryButton iconOnly=this.iconsOnly)
            Default=(component DefaultButton iconOnly=this.iconsOnly)
            Danger=(component DangerButton iconOnly=this.iconsOnly)
            Wrapped=WrappedButton
          )
        }}
      </div>
    {{/if}}
  </template>
}
