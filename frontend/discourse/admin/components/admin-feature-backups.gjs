import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminBackupsActions from "discourse/admin/components/admin-backups-actions";
import AdminBackupsFiles from "discourse/admin/components/admin-backups-files";
import AdminBackupsLogs from "discourse/admin/components/admin-backups-logs";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import PluginOutlet from "discourse/components/plugin-outlet";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

const TAB_URL = "/admin/features/backups";

// Spike: Backups › Backups and › Logs are today's backup files and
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
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.adminBackups.unsubscribe();
  }

  get restoreSettingsUrl() {
    return `${TAB_URL}/settings`;
  }

  @action
  async load() {
    await this.adminBackups.loadStatus();
    if (this.args.tab === "backups") {
      await this.adminBackups.refreshBackups();
    } else {
      await this.adminBackups.preloadLogs();
    }
    this.loaded = true;
  }

  <template>
    <PluginOutlet @name="before-backup-list" />

    <AdminLoadedContent @load={{this.load}} @loaded={{this.loaded}}>
      {{#if (eq @tab "logs")}}
        {{#if this.siteSettings.enable_backups}}
          <DPageSubheader>
            <:actions as |actions|>
              <AdminBackupsActions
                @actions={{actions}}
                @backups={{this.adminBackups.status}}
              />
            </:actions>
            <:moreActions as |actions|>
              <AdminBackupsActions
                @actions={{actions}}
                @backups={{this.adminBackups.status}}
                @more={{true}}
              />
            </:moreActions>
          </DPageSubheader>
        {{/if}}
        <AdminBackupsLogs
          @logs={{this.adminBackups.logs}}
          @status={{this.adminBackups.status}}
        />
      {{else}}
        <AdminBackupsFiles @restoreSettingsUrl={{this.restoreSettingsUrl}} />
      {{/if}}
    </AdminLoadedContent>
  </template>
}
