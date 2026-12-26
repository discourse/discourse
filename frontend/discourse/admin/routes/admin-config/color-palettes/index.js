import { getOwner } from "@ember/owner";
import Route from "@ember/routing/route";
import ColorPalettesList from "discourse/admin/lib/color-palettes-list";
import { ajax } from "discourse/lib/ajax";

export default class AdminConfigColorPalettesIndexRoute extends Route {
  async model() {
    const value = await ajax("/admin/config/colors");
    return value;
  }

  setupController(controller, model) {
    super.setupController(controller, model);
    const palettes = new ColorPalettesList(getOwner(this));
    palettes.setPalettes(model);
    controller.palettes = palettes;
  }
}
