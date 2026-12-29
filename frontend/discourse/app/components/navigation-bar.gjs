import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import NavigationItem from "discourse/components/navigation-item";
import PluginOutlet from "discourse/components/plugin-outlet";
import DMenu from "discourse/float-kit/components/d-menu";
import lazyHash from "discourse/helpers/lazy-hash";
import { filterTypeForMode } from "discourse/lib/filter-mode";
import { applyValueTransformer } from "discourse/lib/transformer";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DHorizontalOverflowNav from "discourse/ui-kit/d-horizontal-overflow-nav";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const NavigationList = <template>
  {{#if @plain}}
    <ul class="nav nav-pills" ...attributes>{{yield}}</ul>
  {{else}}
    <DHorizontalOverflowNav
      class="nav"
      ...attributes
      @ariaLabel={{i18n "topic.list"}}
    >
      {{yield}}
    </DHorizontalOverflowNav>
  {{/if}}
</template>;

export default class NavigationBarComponent extends Component {
  @service mobileTabBar;
  @service site;

  get filterType() {
    return filterTypeForMode(this.args.filterMode);
  }

  get selectedNavItem() {
    const { navItems } = this.args;
    let item = navItems.find((i) => i.active === true);

    item = item || navItems.find((i) => i.filterType === this.filterType);

    return item || navItems[0];
  }

  get showDropdown() {
    // The tab bar shows the views as pills beside it, not as a dropdown
    return applyValueTransformer(
      "navigation-bar-dropdown-mode",
      this.site.mobileView && !this.mobileTabBar.enabled
    );
  }

  get navigationBarIcon() {
    return applyValueTransformer(
      "navigation-bar-dropdown-icon",
      "discourse-chevron-expand"
    );
  }

  @action
  onRegisterApi(api) {
    this.dMenu = api;
  }

  <template>
    <NavigationList
      id="navigation-bar"
      ...attributes
      @plain={{or this.showDropdown this.mobileTabBar.enabled}}
    >
      {{#if this.showDropdown}}
        <li>
          <DMenu
            @autofocus={{true}}
            @identifier="list-control-toggle-link"
            @modalForMobile={{true}}
            @onRegisterApi={{this.onRegisterApi}}
          >
            <:trigger>
              <span
                class="list-control-toggle-link__text"
              >{{this.selectedNavItem.displayName}}</span>
              {{dIcon this.navigationBarIcon}}
            </:trigger>

            <:content>
              <DDropdownMenu {{on "click" this.dMenu.close}} as |dropdown|>
                {{#each @navItems as |navItem|}}
                  <NavigationItem
                    class={{concat "nav-item_" navItem.name}}
                    @category={{@category}}
                    @content={{navItem}}
                    @filterMode={{@filterMode}}
                  />

                {{/each}}
                <dropdown.item>
                  <PluginOutlet
                    @name="extra-nav-item"
                    @outletArgs={{lazyHash
                      category=@category
                      tag=@tag
                      filterMode=@filterMode
                    }}
                  />
                </dropdown.item>
              </DDropdownMenu>
            </:content>
          </DMenu>
        </li>
        <li>
          <PluginOutlet
            @name="inline-extra-nav-item"
            @outletArgs={{lazyHash category=@category filterMode=@filterMode}}
          />
        </li>
      {{else}}
        {{#each @navItems as |navItem|}}
          <NavigationItem
            class={{concat "nav-item_" navItem.name}}
            @category={{@category}}
            @content={{navItem}}
            @countAsBadge={{@countAsBadge}}
            @filterMode={{@filterMode}}
          />
        {{/each}}
        <PluginOutlet
          @name="extra-nav-item"
          @outletArgs={{lazyHash
            category=@category
            tag=@tag
            filterMode=@filterMode
          }}
        />

      {{/if}}
    </NavigationList>
  </template>
}
