import Component from "@glimmer/component";
import { action } from "@ember/object";
import { underscore } from "@ember/string";
import { deepEqual } from "discourse/lib/object";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

export default class EditCategoryTab extends Component {
  get active() {
    return deepEqual(this.args.selectedTab, this.args.tab);
  }

  get tabClassName() {
    return `edit-category-${this.args.tab}`;
  }

  get title() {
    return this.args.tabTitle ?? i18n(`category.${underscore(this.args.tab)}`);
  }

  @action
  select(event) {
    event.preventDefault();
    this.args.onSelect(this.args.tab);
  }

  <template>
    <li
      class={{dConcatClass (if this.active "active") this.tabClassName}}
      ...attributes
    >
      <a class={{if this.active "active"}} href {{on "click" this.select}}>
        {{this.title}}
      </a>
    </li>
  </template>
}
