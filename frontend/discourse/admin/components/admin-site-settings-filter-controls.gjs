import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import { i18n } from "discourse-i18n";

const ALL = "all";
const OVERRIDDEN = "overridden";

const SHOW_OPTIONS = [
  { value: ALL, label: i18n("admin.settings.filter_all") },
  { value: OVERRIDDEN, label: i18n("admin.settings.show_overriden") },
];

export default class AdminSiteSettingsFilterControls extends Component {
  @tracked onlyOverridden = false;

  filter = this.args.initialFilter || "";

  @action
  resetFilters() {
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
  onChangeText(event) {
    this.filter = event.target.value;
    this.onChangeFilter();
  }

  @action
  onChangeShown(value) {
    this.onlyOverridden = value === OVERRIDDEN;
    this.onChangeFilter();
  }

  @action
  runInitialFilter() {
    this.filter = this.args.initialFilter || "";
    this.onChangeFilter();
  }

  <template>
    <div
      class="admin-site-settings-filter-controls"
      {{didInsert this.runInitialFilter}}
      {{didUpdate this.runInitialFilter @initialFilter}}
    >
      <DFilterControls
        @dropdownOptions={{SHOW_OPTIONS}}
        @dropdownValue={{if this.onlyOverridden OVERRIDDEN ALL}}
        @initialTextFilter={{@initialFilter}}
        @inputPlaceholder={{i18n "type_to_filter"}}
        @onDropdownFilterChange={{this.onChangeShown}}
        @onResetFilters={{this.resetFilters}}
        @onTextFilterChange={{this.onChangeText}}
        @showNoResults={{false}}
      />
    </div>
  </template>
}
