import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";

export default class AdminProblemChecksIndexController extends Controller {
  @service router;

  @action
  refresh() {
    this.router.refresh();
  }
}
