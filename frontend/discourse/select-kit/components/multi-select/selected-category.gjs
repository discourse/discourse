import { on } from "@ember/modifier";
import { computed } from "@ember/object";
import { trustHTML } from "@ember/template";
import { classNames } from "@ember-decorators/component";
import deprecated from "discourse/lib/deprecated";
import SelectedNameComponent from "discourse/select-kit/components/selected-name";
import { categoryBadgeHTML } from "discourse/ui-kit/helpers/d-category-link";
import dIcon from "discourse/ui-kit/helpers/d-icon";

@classNames("selected-category")
export default class SelectedCategory extends SelectedNameComponent {
  init() {
    super.init(...arguments);

    deprecated(
      "discourse/select-kit/components/multi-select/selected-category is deprecated and will be removed.",
      {
        id: "discourse.select-kit.unused-components",
        since: "2026.12.0",
      }
    );
  }

  @computed("item")
  get badge() {
    return trustHTML(
      categoryBadgeHTML(this.item, {
        allowUncategorized: true,
        link: false,
      })
    );
  }

  <template>
    <div
      class="select-kit-selected-name selected-name choice"
      data-name={{this.name}}
      data-value={{this.value}}
      tabindex="0"
      title={{this.title}}
      {{on "click" this.onSelectedNameClick}}
    >
      <div class="body">
        {{this.badge}}
        {{dIcon "xmark"}}
      </div>
    </div>
  </template>
}
