import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import AdminFeatureToggle from "discourse/admin/components/admin-feature-toggle";
import { ADMIN_IA_FORMS } from "discourse/admin/lib/admin-ia-forms";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Spike: one tab of a feature page. Common settings show up front; advanced
// settings (and the ones a purpose-built form sets) sit behind a
// disclosure. Legacy settings are only counted. Functionality that isn't a
// setting (lists, editors, logs) opens the admin page that has it today.
export default class AdminFeatureTab extends Component {
  @tracked showAdvanced = false;

  toggleAdvanced = () => {
    this.showAdvanced = !this.showAdvanced;
  };

  get common() {
    return this.args.settings.common ?? [];
  }

  get advanced() {
    return [
      ...(this.args.settings.advanced ?? []),
      ...(this.args.settings.form ?? []),
    ];
  }

  get form() {
    return ADMIN_IA_FORMS[`${this.args.item?.id}/${this.args.tab.id}`];
  }

  get legacyCount() {
    return this.args.settings.legacy?.length ?? 0;
  }

  get hasPage() {
    return Boolean(this.args.tab.route || this.args.tab.href);
  }

  get advancedLabel() {
    const key = this.showAdvanced ? "hide_advanced" : "show_advanced";
    return i18n(`admin.new_navigation.tab.${key}`, {
      count: this.advanced.length,
    });
  }

  <template>
    <div class="admin-feature-tab" data-tab-id={{@tab.id}}>
      <AdminFeatureToggle
        @name={{@tab.name}}
        @setting={{toggleSettingFor @item.id @tab.id}}
      />
      {{#if @tab.description}}
        <p class="admin-feature-tab__description">{{@tab.description}}</p>
      {{/if}}

      {{#if this.hasPage}}
        <DButton
          class="btn-default admin-feature-tab__page"
          @href={{@tab.href}}
          @icon="up-right-from-square"
          @route={{@tab.route}}
          @routeModels={{@tab.routeModels}}
          @translatedLabel={{i18n
            "admin.new_navigation.tab.manage"
            name=@tab.name
          }}
        />
      {{/if}}

      {{#if this.common.length}}
        <AdminAreaSettings @names={{this.common}} @showBreadcrumb={{false}} />
      {{/if}}

      {{#if this.form}}
        <this.form />
      {{/if}}

      {{#if this.advanced.length}}
        <section class="admin-feature-tab__advanced">
          <DButton
            class="btn-flat admin-feature-tab__advanced-toggle"
            @action={{this.toggleAdvanced}}
            @icon={{if this.showAdvanced "angle-down" "angle-right"}}
            @translatedLabel={{this.advancedLabel}}
          />
          {{#if this.showAdvanced}}
            <AdminAreaSettings
              @names={{this.advanced}}
              @showBreadcrumb={{false}}
            />
          {{/if}}
        </section>
      {{/if}}

      {{#if this.legacyCount}}
        <p class="admin-feature-tab__legacy">
          {{i18n
            "admin.new_navigation.tab.legacy_hidden"
            count=this.legacyCount
          }}
        </p>
      {{/if}}
    </div>
  </template>
}
