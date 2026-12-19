import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";

export default class AdminUsersListShowController extends Controller {
  /** @type {import("discourse/admin/lib/users-list").default | null} */
  @tracked list = null;
}
