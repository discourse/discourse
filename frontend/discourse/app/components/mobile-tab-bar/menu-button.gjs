import Component from "@glimmer/component";
import { service } from "@ember/service";
import { MAIN_PANEL } from "discourse/lib/sidebar/panels";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class MobileTabBarMenuButton extends Component {
  @service currentUser;
  @service mobileTabBar;

  get ariaLabel() {
    const count = this.currentUser?.reviewable_count;

    return count
      ? i18n("mobile_tab_bar.menu_with_reviewables", { count })
      : i18n("mobile_tab_bar.menu");
  }

  <template>
    <DButton
      class="btn-default mobile-tab-bar__menu"
      @action={{this.mobileTabBar.toggleMenu}}
      @ariaExpanded={{eq this.mobileTabBar.openMenuPanelKey MAIN_PANEL}}
      @title="mobile_tab_bar.menu"
      @translatedAriaLabel={{this.ariaLabel}}
    >
      <span class="mobile-tab-bar__indicator">
        {{dIcon "bars"}}
        {{#if this.currentUser.reviewable_count}}
          <span class="mobile-tab-bar__badge">
            <span class="mobile-tab-bar__count">
              {{this.currentUser.reviewable_count}}
            </span>
          </span>
        {{/if}}
      </span>
    </DButton>
  </template>
}
