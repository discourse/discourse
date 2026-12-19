import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminBackupsActions from "discourse/admin/components/admin-backups-actions";
import AdminBackupsFiles from "discourse/admin/components/admin-backups-files";
import AdminBackupsLogs from "discourse/admin/components/admin-backups-logs";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

const TAB_URL = "/admin/features/advanced/backups";

// Spike: Advanced › Backups › Backups and › Logs are today's backup files and
// logs, sharing the backup status and operations with /admin/backups.
// Starting a backup or a restore opens the Logs tab.
export default class AdminFeatureBackups extends Component {
  @service adminBackups;
  @service router;
  @service siteSettings;

  @tracked loaded = false;

  constructor() {
    super(...arguments);
    this.adminBackups.subscribe(() =>
      this.router.transitionTo(`${TAB_URL}/logs`)
    );
    this.load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.adminBackups.unsubscribe();
  }

  get restoreSettingsUrl() {
    return `${TAB_URL}/settings`;
  }

  async load() {
    try {
      await this.adminBackups.loadStatus();
    } catch (error) {
      popupAjaxError(error);
      return;
    }
    if (this.args.tab === "backups") {
      await this.adminBackups.refreshBackups();
    } else {
      await this.adminBackups.preloadLogs();
    }
    this.loaded = true;
  }

  <template>
    <DConditionalLoadingSpinner @condition={{not this.loaded}}>
      {{#if (eq @tab "logs")}}
        {{#if this.siteSettings.enable_backups}}
          <DPageSubheader>
            <:actions as |actions|>
              <AdminBackupsActions
                @actions={{actions}}
                @backups={{this.adminBackups.status}}
              />
            </:actions>
          </DPageSubheader>
        {{/if}}
        <AdminBackupsLogs
          @logs={{this.adminBackups.logs}}
          @status={{this.adminBackups.status}}
        />
      {{else}}
        <AdminBackupsFiles
          @embedded={{true}}
          @restoreSettingsUrl={{this.restoreSettingsUrl}}
        />
      {{/if}}
    </DConditionalLoadingSpinner>
  </template>
}
