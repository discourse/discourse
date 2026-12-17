import Component from "@glimmer/component";
import { service } from "@ember/service";
import { homeActions } from "discourse/admin/lib/admin-ia-actions";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Spike: "Turn on/off …" and "Search all settings for …" for the Home search.
export default class AdminHomeActions extends Component {
  @service adminFeatureToggles;

  isOn = (setting) =>
    this.adminFeatureToggles.has(setting)
      ? this.adminFeatureToggles.isOn(setting)
      : undefined;

  constructor() {
    super(...arguments);
    this.adminFeatureToggles.load();
  }

  get actions() {
    return homeActions(this.args.filter ?? "", this.isOn).map((action) =>
      action.type === "toggle"
        ? {
            ...action,
            label: i18n(
              `admin.new_navigation.home.${action.on ? "turn_on" : "turn_off"}`,
              { name: action.name }
            ),
            icon: action.on ? "toggle-on" : "toggle-off",
            run: () => this.adminFeatureToggles.toggle(action.setting),
          }
        : {
            ...action,
            label: i18n("admin.new_navigation.home.search_all_settings", {
              term: action.term,
            }),
            icon: "gear",
            href: getURL(
              `/admin/all-settings?filter=${encodeURIComponent(action.term)}`
            ),
          }
    );
  }

  <template>
    {{#if this.actions.length}}
      <ul class="admin-home-actions">
        {{#each this.actions as |homeAction|}}
          <li
            class="admin-home-actions__action"
            data-action-type={{homeAction.type}}
          >
            <DButton
              class="btn-transparent admin-home-actions__button"
              @action={{homeAction.run}}
              @href={{homeAction.href}}
              @icon={{homeAction.icon}}
              @translatedLabel={{homeAction.label}}
            />
          </li>
        {{/each}}
      </ul>
    {{/if}}
  </template>
}
