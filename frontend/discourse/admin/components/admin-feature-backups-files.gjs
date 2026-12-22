import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminBackupsFiles from "discourse/admin/components/admin-backups-files";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import PluginOutlet from "discourse/components/plugin-outlet";

const TAB_URL = "/admin/features/advanced/backups";

/**
 * Today's backup files (/admin/backups) in the Advanced › Backups › Backups
 * tab, with the backup operations and the plugin outlets today's page has.
 */
export default class AdminFeatureBackupsFiles extends Component {
  @service adminBackups;
  @service router;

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

  @action
  async load() {
    await this.adminBackups.loadStatus();
    await this.adminBackups.refreshBackups();
    this.loaded = true;
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.loaded}}>
      {{! Today's page scopes the list's styles to this class }}
      <div class="admin-backups">
        <PluginOutlet
          @deprecated={{hash
            since="2026.12.0"
            message="The before-backup-list outlet will be removed when backups move to the Advanced › Backups feature of the new admin navigation."
          }}
          @name="before-backup-list"
        />
        <AdminBackupsFiles
          @embedded={{true}}
          @restoreSettingsUrl="/admin/features/advanced/backups/settings"
        />
      </div>
    </AdminLoadedContent>
  </template>
}
