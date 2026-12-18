import Route from "@ember/routing/route";
import { ajax } from "discourse/lib/ajax";

export default class AdminConfigColorPalettesIndexRoute extends Route {
  async model() {
    const value = await ajax("/admin/config/colors");
    return value;
  }

  setupController(controller, model) {
    super.setupController(controller, model);
    controller.setPalettes(model);
  }
}
