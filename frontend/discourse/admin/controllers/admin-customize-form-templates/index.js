import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { transitionToAdminPage } from "discourse/admin/lib/admin-detail-routes";

export default class AdminCustomizeFormTemplatesIndex extends Controller {
  @service router;
  @service siteSettings;

  @action
  newTemplate() {
    transitionToAdminPage(
      this.router,
      this.siteSettings,
      "adminCustomizeFormTemplates.new"
    );
  }

  @action
  reload() {
    this.send("reloadModel");
  }
}
