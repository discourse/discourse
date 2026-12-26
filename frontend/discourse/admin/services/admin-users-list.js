import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";

// Shown emails hold on another list and after opening a user, as on today's
// users list.
export default class AdminUsersListService extends Service {
  @tracked showEmails = false;
}
