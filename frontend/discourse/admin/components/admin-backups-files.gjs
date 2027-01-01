import Component from "@glimmer/component";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import AdminBackupsActions from "discourse/admin/components/admin-backups-actions";
import UppyBackupUploader from "discourse/admin/components/uppy-backup-uploader";
import humanSize from "discourse/admin/helpers/human-size";
import PluginOutlet from "discourse/components/plugin-outlet";
import DMenu from "discourse/float-kit/components/d-menu";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

/**
 * Today's backup files list. `@embedded` (the Advanced › Backups › Backups
 * tab): no title, and the page's actions also have the backup operations and
 * the `downloader` outlet, as today's page has them in its header.
 */
export default class AdminBackupsFiles extends Component {
  @service adminBackups;
  @service siteSettings;

  get status() {
    return this.adminBackups.status;
  }

  get restoreSettingsUrl() {
    return getURL(
      this.args.restoreSettingsUrl ??
        "/admin/backups/settings?filter=allow_restore"
    );
  }

  get restoreTitle() {
    if (!this.status?.allowRestore) {
      return "admin.backups.operations.restore.is_disabled_title";
    } else if (this.status?.isOperationRunning) {
      return "admin.backups.operations.is_running";
    } else {
      return "admin.backups.operations.restore.title";
    }
  }

  get deleteTitle() {
    if (this.status?.isOperationRunning) {
      return "admin.backups.operations.is_running";
    }
    return "admin.backups.operations.destroy.title";
  }

  <template>
    <DPageSubheader
      @collapseMoreActions={{this.siteSettings.enable_backups}}
      @titleLabel={{unless @embedded (i18n "admin.backups.files_title")}}
    >
      <:actions as |actions|>
        <actions.Wrapped as |wrapped|>
          {{#if this.siteSettings.enable_backups}}
            <UppyBackupUploader
              class={{wrapped.buttonClass}}
              @icon={{if @embedded "upload"}}
              @secondary={{@embedded}}
              @uppyUpload={{this.adminBackups.uppyUpload}}
            />
          {{/if}}
        </actions.Wrapped>
        {{#if @embedded}}
          <PluginOutlet
            @deprecated={{hash
              since="2026.12.0"
              message="The downloader outlet will be removed when backups move to the Advanced › Backups feature of the new admin navigation."
            }}
            @name="downloader"
          />
          {{#if this.siteSettings.enable_backups}}
            <AdminBackupsActions
              @actions={{actions}}
              @backups={{this.status}}
              @only="main"
            />
          {{/if}}
        {{/if}}
      </:actions>
      <:moreActions as |actions|>
        {{#if (and @embedded this.siteSettings.enable_backups)}}
          <AdminBackupsActions
            @actions={{actions}}
            @backups={{this.status}}
            @only="more"
          />
        {{/if}}
      </:moreActions>
    </DPageSubheader>

    {{#if this.status.restoreDisabled}}
      <div class="backup-message alert alert-info">
        {{dIcon "circle-info"}}
        {{trustHTML
          (i18n
            "admin.backups.operations.restore.is_disabled"
            url=this.restoreSettingsUrl
          )
        }}
      </div>
    {{/if}}

    <table class="d-table admin-backups-list">
      <thead class="d-table__header">
        <tr class="d-table__row">
          <th class="d-table__header-cell">{{i18n
              "admin.backups.columns.filename"
            }}</th>
          <th class={{if @embedded "d-table__header-cell" "backup-size"}}>{{i18n
              "admin.backups.columns.size"
            }}</th>
          <th class="d-table__header-cell"></th>
        </tr>
      </thead>
      <tbody class="d-table__body">
        {{#each this.adminBackups.backups as |backup|}}
          <tr
            class="d-table__row backup-item-row"
            data-backup-filename={{backup.filename}}
          >
            <td class="d-table__cell --overview">
              <div class="backup-filename">
                {{backup.filename}}
              </div>
            </td>
            <td class="d-table__cell --detail backup-size">
              <div class="d-table__mobile-label">
                {{i18n "admin.backups.columns.size"}}
              </div>
              {{humanSize backup.size}}
            </td>
            <td class="d-table__cell --controls backup-controls">
              <div class="d-table__cell-actions">
                <DButton
                  class="btn-default btn-small backup-item-row__download"
                  @action={{fn this.adminBackups.download backup}}
                  @label="admin.backups.operations.download.label"
                  @title="admin.backups.operations.download.title"
                />

                {{#if this.siteSettings.enable_backups}}
                  <DMenu
                    class="btn-default btn-small"
                    @icon="ellipsis-vertical"
                    @identifier="backup-item-menu"
                    @title={{i18n "more_options"}}
                  >
                    <:content>
                      <DDropdownMenu as |dropdown|>
                        <dropdown.item>
                          <DButton
                            class="btn-transparent backup-item-row__restore"
                            @action={{fn this.adminBackups.startRestore backup}}
                            @disabled={{this.status.restoreDisabled}}
                            @icon="play"
                            @label="admin.backups.operations.restore.label"
                            @title={{this.restoreTitle}}
                          />
                        </dropdown.item>
                        <dropdown.item>
                          <DButton
                            class="btn-transparent --danger backup-item-row__delete"
                            @action={{fn
                              this.adminBackups.destroyBackup
                              backup
                            }}
                            @disabled={{this.status.isOperationRunning}}
                            @icon="trash-can"
                            @label="admin.backups.operations.destroy.title"
                            @title={{this.deleteTitle}}
                          />
                        </dropdown.item>
                      </DDropdownMenu>
                    </:content>
                  </DMenu>
                {{/if}}
              </div>
            </td>
          </tr>
        {{else}}
          <tr>
            <td>{{i18n "admin.backups.none"}}</td>
            <td></td>
            <td></td>
          </tr>
        {{/each}}
      </tbody>
    </table>
  </template>
}
