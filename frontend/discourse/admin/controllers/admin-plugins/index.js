import Controller from "@ember/controller";

export default class AdminPluginsIndexController extends Controller {
  queryParams = ["filter"];

  /** @type {string | null} */
  filter = null;
}
