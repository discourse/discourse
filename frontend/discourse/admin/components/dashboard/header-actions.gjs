import Component from "@glimmer/component";
import { service } from "@ember/service";
import ConfigureMenu from "discourse/admin/components/dashboard/configure-menu";
import ConfigureMenuReorderable from "discourse/admin/components/dashboard/configure-menu-reorderable";
import DashboardDateRange from "discourse/admin/components/dashboard/date-range";
import DMenu from "discourse/float-kit/components/d-menu";
import { i18n } from "discourse-i18n";

// The dashboard's date range and, for admins, its section configuration
// (`@disabled` while the sections load). `@compact` sizes them like a feature
// header's other buttons.
export default class DashboardHeaderActions extends Component {
  @service currentUser;
  @service siteSettings;

  <template>
    <DashboardDateRange
      @compact={{@compact}}
      @endDate={{@endDate}}
      @period={{@period}}
      @setCustomDateRange={{@setCustomDateRange}}
      @setPeriod={{@setPeriod}}
      @startDate={{@startDate}}
    />
    {{#if this.currentUser.admin}}
      <DMenu
        @disabled={{@disabled}}
        @icon="gear"
        @identifier="db-configure"
        @label={{i18n "admin.dashboard.configure.button"}}
        @modalForMobile={{true}}
        @title={{i18n "admin.dashboard.configure.tooltip"}}
        @triggerClass={{if @compact "btn-default btn-small" "btn-default"}}
      >
        <:content>
          {{! TODO (ui-kit-reorderable-list-cleanup) drop the branch and the
              legacy component once the change ships. }}
          {{#if this.siteSettings.enable_new_reordering_controls}}
            <ConfigureMenuReorderable
              @onReorder={{@onReorder}}
              @onToggleVisibility={{@onToggleVisibility}}
              @sections={{@sections}}
            />
          {{else}}
            <ConfigureMenu
              @onReorder={{@onReorder}}
              @onToggleVisibility={{@onToggleVisibility}}
              @sections={{@sections}}
            />
          {{/if}}
        </:content>
      </DMenu>
    {{/if}}
  </template>
}
