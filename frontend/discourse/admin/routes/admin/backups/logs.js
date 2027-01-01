import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminBackupsLogsRoute extends DiscourseRoute {
  @service adminBackups;

  // since the logs are pushed via the message bus
  // we only want to preload them (hence the beforeModel hook)
  beforeModel() {
    this.adminBackups.preloadLogs();
  }

  setupController() {
    /* prevent default behavior */
  }

  titleToken() {
    return i18n("admin.backups.menu.logs");
  }
}
