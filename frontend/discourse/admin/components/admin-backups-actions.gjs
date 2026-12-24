import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

// The site's backup operations, as page actions (`@actions`). `@only` limits
// them to starting or cancelling one ("main") or to the others ("more").
export default class AdminBackupsActions extends Component {
  @service adminBackups;
  @service currentUser;
  @service site;
  @service siteSettings;
  @service dialog;

  // The header's default buttons ignore `@disabled`, so on today's page these
  // stay clickable. The new navigation's tabs disable them by attribute.
  get rollbackDisabled() {
    return this.siteSettings.admin_new_navigation && !this.rollbackEnabled;
  }

  get othersDisabled() {
    return (
      this.siteSettings.admin_new_navigation &&
      this.args.backups.isOperationRunning
    );
  }

  get rollbackEnabled() {
    return (
      this.args.backups.canRollback &&
      this.args.backups.restoreEnabled &&
      !this.args.backups.isOperationRunning
    );
  }

  @action
  toggleReadOnlyMode() {
    if (!this.site.isReadOnly) {
      this.dialog.yesNoConfirm({
        message: i18n("admin.backups.read_only.enable.confirm"),
        didConfirm: () => {
          this.currentUser.set("hideReadOnlyAlert", true);
          this.#toggleReadOnlyMode(true);
        },
      });
    } else {
      this.#toggleReadOnlyMode(false);
    }
  }

  @action
  toggleSiteArchived() {
    if (!this.siteSettings.site_archived) {
      this.dialog.yesNoConfirm({
        message: i18n("admin.backups.site_archived.enable.confirm"),
        didConfirm: () => this.#setSiteArchived(true),
      });
    } else {
      this.#setSiteArchived(false);
    }
  }

  async #toggleReadOnlyMode(enable) {
    try {
      await ajax("/admin/backups/readonly", {
        type: "PUT",
        data: { enable },
      });
      this.site.set("isReadOnly", enable);
    } catch (err) {
      popupAjaxError(err);
    }
  }

  async #setSiteArchived(enable) {
    try {
      await ajax("/admin/site_settings/site_archived", {
        type: "PUT",
        data: { site_archived: enable },
      });
      this.siteSettings.site_archived = enable;
    } catch (err) {
      popupAjaxError(err);
    }
  }

  <template>
    {{#if (neq @only "more")}}
      {{#if @backups.isOperationRunning}}
        <@actions.Danger
          class="admin-backups__cancel"
          @action={{this.adminBackups.cancelOperation}}
          @icon="xmark"
          @label="admin.backups.operations.cancel.label"
          @title="admin.backups.operations.cancel.title"
        />
      {{else}}
        <@actions.Primary
          class="admin-backups__start"
          @action={{this.adminBackups.showStartBackupModal}}
          @icon="rocket"
          @label="admin.backups.operations.backup.label"
          @title="admin.backups.operations.backup.title"
        />
      {{/if}}
    {{/if}}

    {{#if (neq @only "main")}}
      {{#if @backups.canRollback}}
        <@actions.Default
          class="admin-backups__rollback"
          disabled={{this.rollbackDisabled}}
          @action={{this.adminBackups.rollback}}
          @icon="truck-medical"
          @label="admin.backups.operations.rollback.label"
          @title="admin.backups.operations.rollback.title"
        />
      {{/if}}

      <@actions.Default
        class="admin-backups__toggle-read-only"
        disabled={{this.othersDisabled}}
        @action={{this.toggleReadOnlyMode}}
        @icon={{if this.site.isReadOnly "far-eye-slash" "far-eye"}}
        @label={{if
          this.site.isReadOnly
          "admin.backups.read_only.disable.label"
          "admin.backups.read_only.enable.label"
        }}
        @title={{if
          this.site.isReadOnly
          "admin.backups.read_only.disable.title"
          "admin.backups.read_only.enable.title"
        }}
      />

      <@actions.Default
        class="admin-backups__toggle-site-archived"
        disabled={{this.othersDisabled}}
        @action={{this.toggleSiteArchived}}
        @icon="box-archive"
        @label={{if
          this.siteSettings.site_archived
          "admin.backups.site_archived.disable.label"
          "admin.backups.site_archived.enable.label"
        }}
        @title={{if
          this.siteSettings.site_archived
          "admin.backups.site_archived.disable.title"
          "admin.backups.site_archived.enable.title"
        }}
      />
    {{/if}}
  </template>
}
