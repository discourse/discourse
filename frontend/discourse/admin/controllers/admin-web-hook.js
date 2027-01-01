import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";
import {
  adminPageRoute,
  transitionToAdminPage,
} from "discourse/admin/lib/admin-detail-routes";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

export default class AdminWebHookController extends Controller {
  @service dialog;
  @service router;
  @service siteSettings;

  @tracked status;

  queryParams = ["status"];

  get listRoute() {
    return adminPageRoute("adminWebHooks", [], this.siteSettings);
  }

  @action
  edit() {
    return this.router.transitionTo("adminWebHookEdit", this.model);
  }

  @action
  destroyWebhook() {
    return this.dialog.deleteConfirm({
      message: i18n("admin.web_hooks.delete_confirm"),
      didConfirm: async () => {
        try {
          await this.model.destroyRecord();
          transitionToAdminPage(
            this.router,
            this.siteSettings,
            "adminWebHooks"
          );
        } catch (e) {
          popupAjaxError(e);
        }
      },
    });
  }
}
