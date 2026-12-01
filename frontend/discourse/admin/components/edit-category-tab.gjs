import Component from "@glimmer/component";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { scheduleOnce } from "@ember/runloop";
import { underscore } from "@ember/string";
import { isEmpty } from "@ember/utils";
import { addUniqueValueToArray } from "discourse/lib/array-tools";
import getURL from "discourse/lib/get-url";
import { deepEqual } from "discourse/lib/object";
import DiscourseURL from "discourse/lib/url";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

export default class EditCategoryTab extends Component {
  constructor() {
    super(...arguments);
    scheduleOnce("afterRender", this, this.#addToCollection);
  }

  get newCategory() {
    return isEmpty(this.args.params?.slug);
  }

  get active() {
    return deepEqual(this.args.selectedTab, this.args.tab);
  }

  get tabClassName() {
    return `edit-category-${this.args.tab}`;
  }

  get title() {
    return this.args.tabTitle ?? i18n(`category.${underscore(this.args.tab)}`);
  }

  get fullSlug() {
    const { params } = this.args;
    const slugPart =
      params?.parentSlug && params?.slug
        ? `${params.parentSlug}/${params.slug}`
        : params?.slug;
    return getURL(`/c/${slugPart}/edit/${this.args.tab}`);
  }

  @action
  select(event) {
    event?.preventDefault();
    if (this.args.selectedTab === this.args.tab) {
      return;
    }

    this.args.onSelect?.(this.args.tab);
    if (this.newCategory) {
      DiscourseURL.routeTo(getURL(`/new-category/${this.args.tab}`));
    } else {
      DiscourseURL.routeTo(this.fullSlug);
    }
  }

  #addToCollection() {
    addUniqueValueToArray(this.args.panels, this.tabClassName);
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
