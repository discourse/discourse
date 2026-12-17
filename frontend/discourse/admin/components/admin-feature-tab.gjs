import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import DButton from "discourse/ui-kit/d-button";

// Spike: one tab of a feature page. Common settings show up front; advanced
// settings (and settings a purpose-built form will replace) sit behind a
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

  get legacyCount() {
    return this.args.settings.legacy?.length ?? 0;
  }

  get hasPage() {
    return Boolean(this.args.tab.route || this.args.tab.href);
  }

  get advancedLabel() {
    const count = this.advanced.length;
    const noun = count === 1 ? "setting" : "settings";
    return `${this.showAdvanced ? "Hide" : "Show"} ${count} advanced ${noun}`;
  }

  <template>
    <div class="admin-feature-tab" data-tab-id={{@tab.id}}>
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
          @translatedLabel="Manage {{@tab.name}}"
        />
      {{/if}}

      {{#if this.common.length}}
        <AdminAreaSettings @names={{this.common}} @showBreadcrumb={{false}} />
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
          {{this.legacyCount}}
          legacy settings are hidden. Search All settings to find them.
        </p>
      {{/if}}
    </div>
  </template>
}
