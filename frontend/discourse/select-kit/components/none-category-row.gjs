import { computed } from "@ember/object";
import { trustHTML } from "@ember/template";
import { classNames } from "@ember-decorators/component";
import deprecated from "discourse/lib/deprecated";
import CategoryRowComponent from "discourse/select-kit/components/category-row";
import { categoryBadgeHTML } from "discourse/ui-kit/helpers/d-category-link";
import dDirSpan from "discourse/ui-kit/helpers/d-dir-span";

@classNames("none category-row")
export default class NoneCategoryRow extends CategoryRowComponent {
  init() {
    super.init(...arguments);

    deprecated(
      "discourse/select-kit/components/none-category-row is deprecated and will be removed.",
      {
        id: "discourse.select-kit.unused-components",
        since: "2026.12.0",
      }
    );
  }

  @computed("category")
  get badgeForCategory() {
    return trustHTML(
      categoryBadgeHTML(this.category, {
        link: false,
        allowUncategorized: true,
        hideParent: true,
        ancestors: this.category?.predecessors,
      })
    );
  }

  <template>
    {{#if this.category}}
      <div aria-hidden="true" class="category-status">
        {{this.badgeForCategory}}
      </div>

      {{#if this.shouldDisplayDescription}}
        <div aria-hidden="true" class="category-desc">{{dDirSpan
            this.descriptionText
            htmlSafe="true"
          }}</div>
      {{/if}}
    {{else}}
      {{trustHTML this.label}}
    {{/if}}
  </template>
}
