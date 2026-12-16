import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import AdminAreaSettings from "discourse/admin/components/admin-area-settings";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";

// Spike: one tab of a feature page. Common settings show up front; advanced
// settings (and settings a purpose-built form will replace) sit behind a
// disclosure. Legacy settings are only counted.
export default class AdminFeatureTab extends Component {
  @tracked showAdvanced = false;

  ignoreFilterChange = () => {};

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

  get isEmpty() {
    return !this.common.length && !this.advanced.length && !this.legacyCount;
  }

  get advancedLabel() {
    const count = this.advanced.length;
    const noun = count === 1 ? "setting" : "settings";
    return this.showAdvanced
      ? `Hide ${count} advanced ${noun}`
      : `Show ${count} advanced ${noun}`;
  }

  <template>
    <div class="admin-feature-tab" data-tab-id={{@tab.id}}>
      {{#if @tab.description}}
        <p class="admin-feature-tab__description">{{@tab.description}}</p>
      {{/if}}

      {{#if this.isEmpty}}
        <div class="admin-feature-tab__placeholder">
          <p>This tab has no settings of its own yet. Its content lives on the
            <a href={{getURL @item.currentHref}}>current admin page</a>
            for now.</p>
        </div>
      {{/if}}

      {{#if this.common.length}}
        <section class="admin-feature-tab__common">
          <AdminAreaSettings
            @adminSettingsFilterChangedCallback={{this.ignoreFilterChange}}
            @names={{this.common}}
            @showBreadcrumb={{false}}
          />
        </section>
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
              @adminSettingsFilterChangedCallback={{this.ignoreFilterChange}}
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
