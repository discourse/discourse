import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { AUTO_GROUPS } from "discourse/lib/constants";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

/**
 * A feature that is an upcoming change turns on and off on its own tab, with
 * the Upcoming changes page's switch and endpoint (so its audience lock and
 * logging apply) and a link to the change's announcement.
 *
 * @param {string} setting - The upcoming change's setting.
 * @param {string} [heading] - The card's heading; the change's name if absent.
 */
export default class AdminFeatureUpcomingChange extends Component {
  @service adminSiteSettingStore;
  @service site;
  @service toasts;

  @tracked change = null;
  @tracked loaded = false;
  @tracked saving = false;

  constructor() {
    super(...arguments);
    this.load();
  }

  get heading() {
    return this.args.heading ?? this.change?.humanized_name;
  }

  get isEnabled() {
    return this.change?.upcoming_change.enabled_for !== "no_one";
  }

  get learnMoreUrl() {
    return this.change?.upcoming_change.learn_more_url;
  }

  get toggleLabel() {
    return i18n("admin.upcoming_changes.toggle", {
      name: this.change?.humanized_name,
    });
  }

  // The groups to send when switching on, as the Upcoming changes page does:
  // a change whose audience can't be chosen goes to the audience it allows,
  // the rest keep the groups they have.
  get #enableGroupNames() {
    const allowed = this.change.upcoming_change.allow_enabled_for;
    if (
      this.change.group_setting ||
      !allowed ||
      allowed.includes("specific_groups")
    ) {
      return undefined;
    }
    const staff = this.site.groupsById?.[AUTO_GROUPS.staff.id]?.name;
    return allowed.includes("staff") ? [staff ?? AUTO_GROUPS.staff.name] : [];
  }

  async load() {
    try {
      // The statuses the Upcoming changes page lists: the ones you can switch.
      const result = await ajax(
        "/admin/config/upcoming-changes?filter_statuses=experimental,alpha,beta,stable"
      );
      this.change = result.upcoming_changes?.find(
        (change) => change.setting === this.args.setting
      );
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loaded = true;
    }
  }

  @action
  async toggle() {
    if (this.saving) {
      return;
    }
    const enabled = !this.isEnabled;
    const groupNames = enabled ? this.#enableGroupNames : undefined;
    this.saving = true;
    try {
      await ajax("/admin/config/upcoming-changes/toggle", {
        type: "PUT",
        contentType: "application/json",
        data: JSON.stringify({
          enabled,
          setting_name: this.args.setting,
          ...(groupNames === undefined ? {} : { group_names: groupNames }),
        }),
      });
      this.adminSiteSettingStore.invalidateCache();
      this.change = {
        ...this.change,
        value: enabled,
        upcoming_change: {
          ...this.change.upcoming_change,
          enabled_for: enabled ? "everyone" : "no_one",
        },
      };
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n(
            enabled
              ? "admin.upcoming_changes.change_enabled"
              : "admin.upcoming_changes.change_disabled"
          ),
        },
      });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{not this.loaded}}>
      {{#if this.change}}
        <AdminConfigAreaCard
          class="admin-feature-upcoming-change"
          data-setting={{@setting}}
          @translatedHeading={{this.heading}}
        >
          <:headerAction>
            <DToggleSwitch
              aria-label={{this.toggleLabel}}
              class="admin-feature-upcoming-change__toggle"
              disabled={{this.saving}}
              @state={{this.isEnabled}}
              {{on "click" this.toggle}}
            />
          </:headerAction>
          <:content>
            <p class="admin-config-area-card__description">
              {{#if this.change.description}}
                {{trustHTML this.change.description}}
              {{/if}}
              {{#if this.learnMoreUrl}}
                <a
                  class="admin-feature-upcoming-change__learn-more"
                  href={{this.learnMoreUrl}}
                  rel="noopener noreferrer"
                  target="_blank"
                >{{i18n "admin.new_navigation.upcoming_change.learn_more"}}
                  {{dIcon "up-right-from-square"}}</a>
              {{/if}}
            </p>
          </:content>
        </AdminConfigAreaCard>
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
