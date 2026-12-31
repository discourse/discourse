import { action } from "@ember/object";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import Category from "discourse/models/category";
import CategorySelector from "discourse/select-kit/components/category-selector";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class CategoriesField extends BaseField {
  @service siteSettings;

  get categoryIds() {
    return this.args.field?.metadata?.value || [];
  }

  /**
   * The held categories the site has loaded, for the legacy selector.
   *
   * TODO (select-kit-replacement-cleanup): Remove with the legacy selector.
   *
   * @returns {Category[]}
   */
  get categories() {
    return Category.findByIds(this.categoryIds);
  }

  <template>
    <section class="field categories-field">
      <div class="control-group">
        <DAFieldLabel @field={{@field}} @label={{@label}} />

        <div class="controls">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if this.siteSettings.enable_new_select_controls}}
            <DSelectCategory
              @clearMode="button"
              @disabled={{@field.isDisabled}}
              @multiple={{true}}
              @onChange={{this.onChangeCategoryIds}}
              @texts={{hash ariaLabel=@label}}
              @value={{this.categoryIds}}
            />
          {{else}}
            <CategorySelector
              @categories={{this.categories}}
              @onChange={{this.onChangeCategories}}
              @options={{hash clearable=true disabled=@field.isDisabled}}
            />
          {{/if}}

          <DAFieldDescription @description={{@description}} />
        </div>
      </div>
    </section>
  </template>

  @action
  onChangeCategories(categories) {
    this.onChangeCategoryIds(categories?.map((item) => item.id));
  }

  @action
  onChangeCategoryIds(ids) {
    this.mutValue(isBlank(ids) ? undefined : ids);
  }
}
