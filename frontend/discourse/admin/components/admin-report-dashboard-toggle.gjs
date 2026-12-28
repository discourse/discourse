import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

// Data Explorer's dashboard toggle (explorer/index.gjs), for a report from
// /admin/reports.json. Without `@report`, on the report's own page, it loads the
// one of `@type` and only shows if it can be mounted: the report may have its
// own way to the dashboard.
export default class AdminReportDashboardToggle extends Component {
  @service toasts;

  @tracked loaded;
  @tracked mounted;
  @tracked busy = false;

  constructor() {
    super(...arguments);
    if (this.args.report) {
      this.mounted = this.args.report.dashboard_mounted;
    } else {
      this.#load();
    }
  }

  get report() {
    return this.args.report ?? this.loaded;
  }

  get label() {
    return this.mounted
      ? "admin.reports.dashboard.remove"
      : "admin.reports.dashboard.add";
  }

  get mountable() {
    return this.mounted || this.report?.dashboard_mountable;
  }

  get isShown() {
    return this.args.report || this.mountable;
  }

  @action
  async toggle() {
    const mounted = this.mounted;
    this.busy = true;
    try {
      await ajax("/admin/dashboard/reports/mount", {
        type: mounted ? "DELETE" : "POST",
        data: { source: "core_report", identifier: this.report.type },
      });
      this.mounted = !mounted;
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n(
            mounted
              ? "admin.reports.dashboard.removed"
              : "admin.reports.dashboard.added"
          ),
        },
      });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.busy = false;
    }
  }

  async #load() {
    try {
      const { reports } = await ajax("/admin/reports");
      this.loaded = reports.find(({ type }) => type === this.args.type);
      this.mounted = this.loaded?.dashboard_mounted;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    {{#if this.isShown}}
      <DButton
        class="btn-default btn-small admin-report-dashboard-toggle
          {{if this.mounted '--mounted'}}"
        @action={{this.toggle}}
        @ariaLabel={{this.label}}
        @disabled={{or this.busy (not this.mountable)}}
        @icon={{if this.mounted "thumbtack-slash" "thumbtack"}}
        @label={{this.label}}
        @translatedTitle={{unless
          this.mountable
          (i18n "admin.reports.dashboard.unmountable")
        }}
      />
    {{/if}}
  </template>
}
