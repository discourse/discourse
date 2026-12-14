import Controller from "@ember/controller";
import { service } from "discourse/lib/service";

export default class AdminApiKeysController extends Controller {
  @service router;

  get newKeyQueryParams() {
    const username = this.router.currentRoute?.queryParams.username?.trim();
    return { username: username || null };
  }

  get hideTabs() {
    return ["adminApiKeys.show"].includes(this.router.currentRouteName);
  }
}
