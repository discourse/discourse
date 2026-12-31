import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import FilterComponent from "discourse/admin/components/report-filters/filter";
import Category from "discourse/models/category";
import MultipleCategoriesSelector from "discourse/select-kit/components/multiple-categories-selector";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import { i18n } from "discourse-i18n";

export default class CategoryList extends FilterComponent {
  @service siteSettings;

  @tracked selectedCategoryIds = this.args.filter?.default || [];

  /**
   * The held categories the site has loaded, for the legacy selector.
   *
   * TODO (select-kit-replacement-cleanup): Remove with the legacy selector.
   *
   * @returns {Category[]}
   */
  get selectedCategories() {
    return Category.findByIds(this.selectedCategoryIds);
  }

  @action
  onChange(categories) {
    this.selectedCategoryIds = categories.map((category) => category.id);
  }

  @action
  onCategoryIdsChange(ids) {
    this.selectedCategoryIds = ids;
  }

  @action
  onClose() {
    const ids = this.selectedCategoryIds;
    const current = this.args.filter.default || [];

    // apply (and re-run the report) only once the picker closes, and only when
    // the selection actually changed, so each individual pick doesn't refetch
    if (
      ids.length === current.length &&
      ids.every((id) => current.includes(id))
    ) {
      return;
    }

    this.args.applyFilter(this.args.filter.id, ids.length ? ids : undefined);
  }

  <template>
    <div ...attributes>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelectCategory
          @disabled={{@filter.disabled}}
          @multiple={{true}}
          @onChange={{this.onCategoryIdsChange}}
          @onClose={{this.onClose}}
          @texts={{hash placeholder=(i18n "category.all")}}
          @value={{this.selectedCategoryIds}}
        />
      {{else}}
        <MultipleCategoriesSelector
          @categories={{this.selectedCategories}}
          @onChange={{this.onChange}}
          @onClose={{this.onClose}}
          @options={{hash disabled=@filter.disabled none="category.all"}}
        />
      {{/if}}
    </div>
  </template>
}
