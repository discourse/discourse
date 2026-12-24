import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import DFilterControls from "discourse/ui-kit/d-filter-controls";
import { i18n } from "discourse-i18n";

const ALL = "all";
const OVERRIDDEN = "overridden";

const SHOW_OPTIONS = [
  { value: ALL, label: i18n("admin.settings.filter_all") },
  { value: OVERRIDDEN, label: i18n("admin.settings.show_overriden") },
];

export default class AdminSiteSettingsFilterControls extends Component {
  @service capabilities;
  @service siteSettings;

  @tracked filter = this.args.initialFilter || "";
  @tracked onlyOverridden = false;

  /** @type {HTMLElement | null} */
  menuTrigger = null;

  // Today's page keeps its own, with the menu of its categories.
  get hasFilterRow() {
    return this.siteSettings.admin_new_navigation && !this.args.showMenu;
  }

  @action
  registerMenuTrigger(element) {
    this.menuTrigger = element;
  }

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
  onChangeShown(value) {
    this.onlyOverridden = value === OVERRIDDEN;
    this.onChangeFilter();
  }

  @action
  runInitialFilter() {
    if (this.args.initialFilter !== this.filter) {
      this.filter = this.args.initialFilter;
    }
    this.onChangeFilter();
  }

  @action
  toggleMenu() {
    this.args.onToggleMenu(this.menuTrigger);
  }

  <template>
    {{#if this.hasFilterRow}}
      <div
        class="admin-site-settings-filters"
        {{didInsert this.runInitialFilter}}
        {{didUpdate this.runInitialFilter @initialFilter}}
      >
        <DFilterControls
          @dropdownOptions={{SHOW_OPTIONS}}
          @dropdownValue={{if this.onlyOverridden OVERRIDDEN ALL}}
          @initialTextFilter={{@initialFilter}}
          @inputPlaceholder={{i18n "type_to_filter"}}
          @onDropdownFilterChange={{this.onChangeShown}}
          @onResetFilters={{this.clearFilter}}
          @onTextFilterChange={{this.onChangeFilterInput}}
          @showNoResults={{false}}
        />
      </div>
    {{else}}
      <div
        class="admin-controls admin-site-settings-filter-controls"
        {{didInsert this.runInitialFilter}}
        {{didUpdate this.runInitialFilter @initialFilter}}
      >
        <div class="controls">
          <div class="inline-form">
            {{#if (and @showMenu (not this.capabilities.viewport.sm))}}
              <DButton
                class="btn-default menu-toggle"
                @action={{this.toggleMenu}}
                @icon="bars"
                {{didInsert this.registerMenuTrigger}}
              />
            {{/if}}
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
    {{/if}}
  </template>
}
