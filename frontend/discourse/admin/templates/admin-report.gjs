import Component from "@glimmer/component";
import { service } from "@ember/service";
import AdminDetailPage from "discourse/admin/components/admin-detail-page";
import AdminFeatureShell from "discourse/admin/components/admin-feature-shell";
import { currentFeatureTrail } from "discourse/admin/lib/admin-ia-feature-trail";
import AdminReportsShow from "discourse/admin/templates/admin-reports/show";

// A report a feature's own tab opens (a plugin's) shows in that feature's
// header and tabs; any other report is a page under the Reports tab.
export default class AdminReportTemplate extends Component {
  @service currentUser;
  @service router;
  @service siteSettings;

  get inOwnFeature() {
    return !!currentFeatureTrail({
      currentUser: this.currentUser,
      router: this.router,
      siteSettings: this.siteSettings,
    })?.ownPage;
  }

  // Its feature's tabs lead away; only the way back to the dashboard stays.
  get hidesBackButton() {
    return !this.args.controller.returnsToDashboard;
  }

  <template>
    {{#if this.inOwnFeature}}
      <div
        class="admin-container admin-config-page__main-area admin-report-page"
      >
        <AdminFeatureShell>
          <AdminReportsShow
            @controller={{@controller}}
            @hideBackButton={{this.hidesBackButton}}
            @model={{@model}}
            @showDashboardToggle={{this.currentUser.admin}}
          />
        </AdminFeatureShell>
      </div>
    {{else}}
      <AdminDetailPage @className="admin-report-page">
        <AdminReportsShow
          @controller={{@controller}}
          @model={{@model}}
          @showDashboardToggle={{this.currentUser.admin}}
        />
      </AdminDetailPage>
    {{/if}}
  </template>
}
