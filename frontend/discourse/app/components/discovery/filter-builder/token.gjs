import Component from "@glimmer/component";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import {
  filterEditorData,
  findCategory,
  iconForFilter,
  literalLabel,
} from "discourse/components/discovery/filter-builder/helpers";
import FilterTokenEditor from "discourse/components/discovery/filter-builder/token-editor";
import DMenu from "discourse/float-kit/components/d-menu";
import { parseFilterToken } from "discourse/lib/filter-query-tokens";
import FilterSuggestions from "discourse/lib/filter-suggestions";
import DButton from "discourse/ui-kit/d-button";
import dCategoryBadge from "discourse/ui-kit/helpers/d-category-badge";
import { categoryBadgeHTML } from "discourse/ui-kit/helpers/d-category-link";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

/**
 * A committed segment of the filter query rendered as a removable chip.
 * Filters (`name:value`) get a value picker; free text is edited inline.
 */
export default class FilterNavigationToken extends Component {
  /** Every category in the value, or none if any slug is unknown. */
  get categories() {
    if (!this.isCategory || !this.token.value) {
      return [];
    }

    const categories = this.token.value.split(",").map(findCategory);
    return categories.every(Boolean) ? categories : [];
  }

  get displayPrefix() {
    if (this.isExcluded) {
      return "";
    }
    return this.isCategory
      ? this.token.prefix.replace("=", "")
      : this.token.prefix;
  }

  get displayValue() {
    return literalLabel(this.token, this.tip?.type) ?? this.token.value;
  }

  get editLabel() {
    if (this.isExcluded) {
      return i18n("filter.edit_excluded_token", {
        name: this.token.filterName,
        value: this.excludedValue,
      });
    }
    return i18n("filter.edit_token", { name: this.token.filterName });
  }

  get editorData() {
    return filterEditorData({
      filterName: this.token.filterName,
      prefix: this.token.prefix,
      value: this.token.value,
      tips: this.args.tips,
      tokens: this.args.tokens,
      index: this.args.index,
      creatorKinds: this.args.creatorKinds,
      onCommit: this.commitValue,
    });
  }

  get excludedValue() {
    const categories = this.categories;
    if (!categories.length) {
      return this.token.value;
    }

    const names = categories.map((category) => category.name).join(", ");
    return this.includesSubcategories || !this.subcategories.length
      ? names
      : i18n("filter.category_token.only", { categories: names });
  }

  get icon() {
    if (!this.isFilter) {
      return null;
    }
    // the category badge already says what it is
    if (this.categories.length) {
      return null;
    }
    return iconForFilter(this.token.filterName, this.tip, this.token.value);
  }

  get includesSubcategories() {
    return !this.token.prefix.includes("=");
  }

  get isCategory() {
    return this.tip?.type === "category";
  }

  get isExcluded() {
    return this.token.prefix.includes("-") && this.token.filterName !== "order";
  }

  get isFilter() {
    return !!this.token.filterName;
  }

  /** "{badges} only", when subcategories exist but are left out. */
  get onlyLabel() {
    if (this.includesSubcategories || !this.subcategories.length) {
      return null;
    }

    const badges = this.categories
      // a link here would navigate away instead of opening the picker
      .map((c) =>
        categoryBadgeHTML(c, { allowUncategorized: true, link: false })
      )
      .join(", ");

    return trustHTML(
      i18n("filter.category_token.only", { categories: badges })
    );
  }

  get removeLabel() {
    return i18n("filter.remove_token", { token: this.args.raw });
  }

  /** Descendants of the chosen categories, mirroring the server's lookup. */
  get subcategories() {
    const chosen = new Set(this.categories.map((c) => c.id));
    const found = new Map();

    for (const category of this.categories) {
      for (const descendant of category.descendants) {
        if (!chosen.has(descendant.id)) {
          found.set(descendant.id, descendant);
        }
      }
    }

    return [...found.values()];
  }

  get tip() {
    return FilterSuggestions.findTipForFilter(
      this.token.filterName,
      this.args.tips || []
    );
  }

  get token() {
    return parseFilterToken(this.args.raw);
  }

  @action
  commitValue(value, prefix = this.token.prefix) {
    if (!value) {
      this.args.onRemove();
      return;
    }

    const { filterName, prefix: previousPrefix } = this.token;
    if (
      this.isCategory &&
      prefix.includes("=") !== previousPrefix.includes("=") &&
      value.includes(",")
    ) {
      // The subcategory choice belongs to the selected row at the end of the list.
      const categories = value.split(",");
      const selected = categories.pop();
      this.args.onReplace(
        `${previousPrefix}${filterName}:${categories.join(",")}`,
        `${prefix}${filterName}:${selected}`
      );
    } else {
      this.args.onReplace(`${prefix}${filterName}:${value}`);
    }
  }

  <template>
    <span
      class={{dConcatClass
        "filter-navigation-token"
        (if this.isFilter "--filter" "--text")
        (if this.token.prefix "--prefixed")
        (if this.isExcluded "--excluded")
      }}
      data-filter={{this.token.filterName}}
      data-token={{@raw}}
      title={{@raw}}
    >
      {{#if this.isFilter}}
        {{#if (or this.isExcluded this.icon this.displayPrefix)}}
          <span class="filter-navigation-token__name">
            {{#if this.isExcluded}}
              {{dIcon "ban" class="filter-navigation-token__exclude-icon"}}
            {{else if this.displayPrefix}}
              <span class="filter-navigation-token__prefix">
                {{this.displayPrefix}}
              </span>
            {{/if}}
            {{#if this.icon}}
              {{dIcon this.icon}}
            {{/if}}
          </span>
        {{/if}}

        <DMenu
          @ariaLabel={{this.editLabel}}
          @arrow={{false}}
          @identifier="filter-navigation-token-editor"
          @placement="bottom-start"
          @triggerClass="filter-navigation-token__value btn-transparent"
        >
          <:trigger>
            {{#if this.onlyLabel}}
              <span class="filter-navigation-token__category-only">
                {{this.onlyLabel}}
              </span>
            {{else if this.categories.length}}
              <span class="filter-navigation-token__categories">
                {{#each this.categories as |category|}}
                  {{dCategoryBadge category allowUncategorized=true}}
                {{/each}}
              </span>
            {{else if this.token.value}}
              {{this.displayValue}}
            {{else}}
              <span class="filter-navigation-token__value-placeholder">…</span>
            {{/if}}
          </:trigger>
          <:content as |menu|>
            <FilterTokenEditor
              @close={{menu.close}}
              @data={{this.editorData}}
            />
          </:content>
        </DMenu>
      {{else}}
        <button
          class="filter-navigation-token__text"
          type="button"
          {{on "click" @onEdit}}
        >
          {{@raw}}
        </button>
      {{/if}}

      <DButton
        class="filter-navigation-token__remove btn-transparent"
        @action={{@onRemove}}
        @icon="xmark"
        @translatedAriaLabel={{this.removeLabel}}
        @translatedTitle={{this.removeLabel}}
      />
    </span>
  </template>
}
