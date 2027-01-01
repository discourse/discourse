import Route from "@ember/routing/route";
import { service } from "@ember/service";

export default class AdminBackupsIndexRoute extends Route {
  @service adminBackups;

  model() {
    return this.adminBackups.loadBackups();
  }
}
