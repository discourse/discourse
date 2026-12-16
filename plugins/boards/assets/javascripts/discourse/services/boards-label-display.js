import { tracked } from "@glimmer/tracking";
import Service, { service } from "@ember/service";

const EXPANDED_KEY = "boards_labels_expanded";

export default class BoardsLabelDisplay extends Service {
  @service keyValueStore;

  @tracked expanded = this.keyValueStore.getItem(EXPANDED_KEY) === "true";

  toggle() {
    this.expanded = !this.expanded;
    this.keyValueStore.setItem(EXPANDED_KEY, String(this.expanded));
  }
}
