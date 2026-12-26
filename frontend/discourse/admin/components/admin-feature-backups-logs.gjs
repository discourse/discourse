import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminBackupsActions from "discourse/admin/components/admin-backups-actions";
import AdminBackupsLogs from "discourse/admin/components/admin-backups-logs";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";

const LOGS_TAB = "/admin/features/advanced/backups/logs";

/**
 * Today's backup logs (/admin/backups/logs) in the Advanced › Backups › Logs
 * tab, with the backup operations today's page has in its header.
 */
export default class AdminFeatureBackupsLogs extends Component {
  @service adminBackups;
  @service router;
  @service siteSettings;

  @tracked loaded = false;

  constructor() {
    super(...arguments);
    this.adminBackups.subscribe(() => this.router.transitionTo(LOGS_TAB));
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.adminBackups.unsubscribe();
  }

  @action
  async load() {
    await this.adminBackups.loadStatus();
    await this.adminBackups.preloadLogs();
    this.loaded = true;
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.loaded}}>
      {{#if this.siteSettings.enable_backups}}
        <DPageSubheader>
          <:actions as |actions|>
            <AdminBackupsActions
              @actions={{actions}}
              @backups={{this.adminBackups.status}}
              @only="main"
            />
          </:actions>
          <:moreActions as |actions|>
            <AdminBackupsActions
              @actions={{actions}}
              @backups={{this.adminBackups.status}}
              @only="more"
            />
          </:moreActions>
        </DPageSubheader>
      {{/if}}
      <AdminBackupsLogs
        @logs={{this.adminBackups.logs}}
        @status={{this.adminBackups.status}}
      />
    </AdminLoadedContent>
  </template>
}
