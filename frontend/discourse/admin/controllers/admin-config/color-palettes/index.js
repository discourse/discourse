import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";

export default class AdminConfigColorPalettesIndexController extends Controller {
  /** @type {import("discourse/admin/lib/color-palettes-list").default | null} */
  @tracked palettes = null;
}
