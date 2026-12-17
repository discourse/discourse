import { tracked } from "@glimmer/tracking";
import Controller from "@ember/controller";
import { action } from "@ember/object";
import { service } from "@ember/service";

// Spike: query params of embedded tabs. Today's lists write their filters
// and sorting to the URL themselves (DFilterControls); the tab hands them
// back on load, so filtered views can be shared. `list` (the users list
// picker) is a real query param, so Back moves between lists.
export default class AdminFeaturesItemTabController extends Controller {
  @service router;

  @tracked list = null;

  queryParams = ["list"];

  get tabQueryParams() {
    return { ...this.router.currentRoute?.queryParams, list: this.list };
  }

  @action
  changeTabQueryParams({ list }) {
    this.list = list;
  }
}
