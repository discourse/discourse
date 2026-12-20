import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import SiteSetting from "discourse/admin/models/site-setting";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import { i18n } from "discourse-i18n";

// Spike: Developer › Debug, one card per tool that leaves the admin (safe
// mode, Sidekiq, Logster). Sidekiq isn't an Ember route, so its link is a
// raw link (a full page load). Safe mode's card also switches whether members can
// use it (`enable_safe_mode`).
export default class AdminFeatureDebug extends Component {
  @service siteSettings;

  @action
  async toggleSafeMode() {
    const previous = this.siteSettings.enable_safe_mode;
    this.siteSettings.enable_safe_mode = !previous;
    try {
      await SiteSetting.update("enable_safe_mode", !previous);
    } catch (error) {
      this.siteSettings.enable_safe_mode = previous;
      popupAjaxError(error);
    }
  }

  <template>
    <div class="admin-feature-debug">
      <AdminConfigAreaCard
        class="admin-feature-debug__safe-mode"
        @description="admin.new_navigation.debug.safe_mode.description"
        @heading="admin.new_navigation.debug.safe_mode.title"
      >
        <:headerAction>
          <DToggleSwitch
            aria-label={{i18n "admin.new_navigation.debug.safe_mode.allow"}}
            @state={{this.siteSettings.enable_safe_mode}}
            {{on "click" this.toggleSafeMode}}
          />
        </:headerAction>
        <:content>
          <DButton
            class="btn-default"
            @href="/safe-mode"
            @label="admin.new_navigation.debug.safe_mode.open"
          />
        </:content>
      </AdminConfigAreaCard>
      <AdminConfigAreaCard
        class="admin-feature-debug__background-jobs"
        @description="admin.new_navigation.debug.background_jobs.description"
        @heading="admin.new_navigation.debug.background_jobs.title"
      >
        <:content>
          <DButton
            class="btn-default raw-link"
            @href="/sidekiq"
            @label="admin.new_navigation.debug.background_jobs.open"
          />
        </:content>
      </AdminConfigAreaCard>
      <AdminConfigAreaCard
        class="admin-feature-debug__error-logs"
        @description="admin.new_navigation.debug.error_logs.description"
        @heading="admin.new_navigation.debug.error_logs.title"
      >
        <:content>
          <DButton
            class="btn-default"
            @href="/logs"
            @label="admin.new_navigation.debug.error_logs.open"
          />
        </:content>
      </AdminConfigAreaCard>
    </div>
  </template>
}
