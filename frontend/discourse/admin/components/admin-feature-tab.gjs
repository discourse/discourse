import Component from "@glimmer/component";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import { i18n } from "discourse-i18n";

// One tab of a feature page: the tab's common settings as a simple form, and
// a button to today's page for what isn't a setting (lists, editors, logs).
export default class AdminFeatureTab extends Component {
  // The feature's header already shows its description.
  get description() {
    const { description } = this.args.tab;
    return description === this.args.item?.description ? null : description;
  }

  // The feature's and the tab's on/off switches already edit their setting
  // (and save at once), so the list leaves it out.
  get common() {
    const toggles = [
      toggleSettingFor(this.args.item?.id),
      toggleSettingFor(this.args.item?.id, this.args.tab.id),
    ];
    return (this.args.settings.common ?? []).filter(
      (name) => !toggles.includes(name)
    );
  }

  get hasPage() {
    return Boolean(this.args.tab.route || this.args.tab.href);
  }

  <template>
    <div class="admin-feature-tab" data-tab-id={{@tab.id}}>
      <AdminFeatureToggle
        @name={{@tab.name}}
        @setting={{toggleSettingFor @item.id @tab.id}}
      />
      {{#if this.description}}
        <p class="admin-feature-tab__description">{{this.description}}</p>
      {{/if}}

      {{#if @tab.stub}}
        <DEmptyState
          @body={{@item.description}}
          @icon={{@item.icon}}
          @identifier="admin-feature-stub"
          @title={{i18n "admin.new_navigation.tab.coming_soon"}}
        />
      {{else if this.hasPage}}
        <DButton
          class="btn-default admin-feature-tab__page"
          @href={{@tab.href}}
          @icon="arrow-right"
          @route={{@tab.route}}
          @routeModels={{@tab.routeModels}}
          @translatedLabel={{i18n
            "admin.new_navigation.tab.manage"
            name=@tab.name
          }}
        />
      {{/if}}

      {{#if this.common.length}}
        <AdminAreaSettings
          @formKitRows={{true}}
          @hideFilter={{true}}
          @names={{this.common}}
          @showBreadcrumb={{false}}
        />
      {{/if}}
    </div>
  </template>
}
