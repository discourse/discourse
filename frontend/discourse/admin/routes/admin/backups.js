import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminBackupsRoute extends DiscourseRoute {
  @service adminBackups;
  @service router;

  titleToken() {
    return i18n("admin.backups.title");
  }

  activate() {
    this.adminBackups.subscribe(() =>
      this.router.transitionTo("admin.backups.logs")
    );
  }

  deactivate() {
    this.adminBackups.unsubscribe();
  }

  model() {
    return this.adminBackups.loadStatus();
  }
}
