import Controller, { inject as controller } from "@ember/controller";
import { action } from "@ember/object";

export default class AdminPermalinksNewController extends Controller {
  @controller adminPermalinks;

  @action
  addPermalink(permalink) {
    this.adminPermalinks.model.unshift(permalink);
  }
}
