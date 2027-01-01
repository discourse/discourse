import Controller, { inject as controller } from "@ember/controller";
import { action } from "@ember/object";

export default class AdminPermalinksEditController extends Controller {
  @controller adminPermalinks;

  @action
  replacePermalink(permalink) {
    const index = this.adminPermalinks.model.findIndex(
      ({ id }) => id === this.model.id
    );
    this.adminPermalinks.model[index] = permalink;
  }
}
