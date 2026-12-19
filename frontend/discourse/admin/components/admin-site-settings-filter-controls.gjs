import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default class AdminSiteSettingsFilterControls extends Component {
  @tracked filter = this.args.initialFilter || "";
  @tracked onlyOverridden = false;

  @action
  clearFilter() {
    this.filter = "";
    this.onlyOverridden = false;
    this.onChangeFilter();
  }

  @action
  onChangeFilter() {
    this.args.onChangeFilter({
      filter: this.filter,
      onlyOverridden: this.onlyOverridden,
    });
  }

  @action
  onChangeFilterInput(event) {
    this.filter = event.target.value;
    this.onChangeFilter();
  }

  @action
  onToggleOverridden(event) {
    this.onlyOverridden = event.target.checked;
    this.onChangeFilter();
  }

  @action
  runInitialFilter() {
    if (this.args.initialFilter !== this.filter) {
      this.filter = this.args.initialFilter;
    }
    this.onChangeFilter();
  }

  <template>
    <div
      class="admin-controls admin-site-settings-filter-controls"
      {{didInsert this.runInitialFilter}}
      {{didUpdate this.runInitialFilter @initialFilter}}
    >
      <div class="controls">
        <div class="inline-form">
          <input
            autocomplete="off"
            class="no-blur admin-site-settings-filter-controls__input"
            id="setting-filter"
            placeholder={{i18n "type_to_filter"}}
            type="text"
            value={{this.filter}}
            {{on "input" this.onChangeFilterInput}}
          />
          <DButton
            class="btn-default"
            id="clear-filter"
            @action={{this.clearFilter}}
            @label="admin.site_settings.clear_filter"
          />
        </div>
      </div>

      <div class="search controls">
        <label class="checkbox-label">
          <Input
            class="toggle-overridden"
            id="setting-filter-toggle-overridden"
            @checked={{this.onlyOverridden}}
            @type="checkbox"
            {{on "click" this.onToggleOverridden}}
          />
          {{i18n "admin.settings.show_overriden"}}
        </label>
      </div>
    </div>
  </template>
}
