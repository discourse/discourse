import Controller from "@ember/controller";
import { service } from "@ember/service";

export default class AdminBackupsLogsController extends Controller {
  @service adminBackups;

  get logs() {
    return this.adminBackups.logs;
  }

  get status() {
    return this.adminBackups.status;
  }
}
