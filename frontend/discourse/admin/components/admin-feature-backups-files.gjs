import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { service } from "@ember/service";
import AdminBackupsFiles from "discourse/admin/components/admin-backups-files";
import PluginOutlet from "discourse/components/plugin-outlet";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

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
    this.#load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.adminBackups.unsubscribe();
  }

  async #load() {
    try {
      await this.adminBackups.loadStatus();
    } catch (error) {
      popupAjaxError(error);
      return;
    }
    await this.adminBackups.refreshBackups();
    this.loaded = true;
  }

  <template>
    <DConditionalLoadingSpinner @condition={{not this.loaded}}>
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
    </DConditionalLoadingSpinner>
  </template>
}
