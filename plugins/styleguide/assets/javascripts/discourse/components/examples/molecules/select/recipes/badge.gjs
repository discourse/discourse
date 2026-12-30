import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import DSelectBadge from "discourse/ui-kit/select/recipes/badges/d-select-badge";

export default class BadgeRecipeExample extends Component {
  @tracked badges = [];
  @tracked value = null;

  constructor() {
    super(...arguments);
    this.#load();
  }

  @action
  change(value) {
    this.value = value;
  }

  async #load() {
    const result = await ajax("/badges.json");
    if (!this.isDestroying) {
      this.badges = result.badges;
    }
  }

  <template>
    <DSelectBadge
      @descriptions={{true}}
      @onChange={{this.change}}
      @options={{this.badges}}
      @value={{this.value}}
    />
  </template>
}
