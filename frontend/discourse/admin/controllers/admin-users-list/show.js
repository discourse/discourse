import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";

export default class AdminUsersListShowController extends Controller {
  @tracked list = null;
  @tracked showEmails = false;

  @action
  setShowEmails(value) {
    this.showEmails = value;
  }
}
