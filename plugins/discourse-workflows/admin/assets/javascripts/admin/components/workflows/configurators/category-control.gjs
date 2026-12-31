import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import Category from "discourse/models/category";
import CategoryChooser from "discourse/select-kit/components/category-chooser";
import CategorySelector from "discourse/select-kit/components/category-selector";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import {
  integerIdsFromValue,
  sameIds,
} from "../../../lib/workflows/id-values.js";
import ExpressionWrapper from "./expression-wrapper.gjs";

export default class CategoryControl extends Component {
  @service siteSettings;

  @tracked selectedCategories = [];

  constructor() {
    super(...arguments);
    this.pendingCategoriesRequest = Promise.resolve();

    // TODO (select-kit-replacement-cleanup): Only the legacy selector needs the loaded categories.
    if (this.multiple && !this.siteSettings.enable_new_select_controls) {
      this.hydrateSelectedCategories();
    }
  }

  get multiple() {
    return Boolean(this.args.schema?.ui?.multiple);
  }

  get clearable() {
    return (
      !this.args.schema?.required &&
      this.siteSettings.allow_uncategorized_topics
    );
  }

  get categoryIds() {
    return integerIdsFromValue(this.args.field.value);
  }

  async updateSelectedCategories(previousRequest) {
    const requestedIds = this.categoryIds;

    let categories;
    try {
      categories = await Category.asyncFindByIds(requestedIds);
    } catch {
      return;
    }

    await previousRequest;

    if (this.isDestroying || !sameIds(this.categoryIds, requestedIds)) {
      return;
    }

    this.selectedCategories = categories.filter(Boolean);
  }

  @action
  hydrateSelectedCategories() {
    const ids = this.categoryIds;
    if (
      sameIds(
        ids,
        this.selectedCategories.map((category) => category.id)
      )
    ) {
      return;
    }

    const previousRequest = this.pendingCategoriesRequest;
    this.pendingCategoriesRequest =
      this.updateSelectedCategories(previousRequest);
  }

  @action
  handleChange(categoryId) {
    this.args.field.set(categoryId == null ? "" : String(categoryId));
  }

  @action
  handleMultiChange(categories) {
    categories = categories || [];
    this.selectedCategories = categories;
    this.args.field.set(categories.map((category) => category.id));
  }

  @action
  handleMultiIdsChange(ids) {
    this.args.field.set(ids);
  }

  <template>
    <ExpressionWrapper
      @dynamicValueHint={{@dynamicValueHint}}
      @field={{@field}}
      @placeholder={{@placeholder}}
      @schema={{@schema}}
      @session={{@session}}
      @supportsExpression={{@supportsExpression}}
    >
      {{#if this.multiple}}
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelectCategory
            @describedBy={{@field.describedBy}}
            @disabled={{@field.disabled}}
            @id={{@field.id}}
            @invalid={{if @field.error true false}}
            @multiple={{true}}
            @onChange={{this.handleMultiIdsChange}}
            @texts={{hash ariaLabel=@field.title placeholder=@placeholder}}
            @value={{this.categoryIds}}
          />
        {{else}}
          <CategorySelector
            @categories={{this.selectedCategories}}
            @onChange={{this.handleMultiChange}}
            @options={{hash translatedNone=@placeholder}}
            {{didUpdate this.hydrateSelectedCategories @field.value}}
          />
        {{/if}}
      {{else}}
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelectCategory
            @clearMode={{if this.clearable "button"}}
            @describedBy={{@field.describedBy}}
            @disabled={{@field.disabled}}
            @id={{@field.id}}
            @invalid={{if @field.error true false}}
            @onChange={{this.handleChange}}
            @permission="create"
            @texts={{hash ariaLabel=@field.title}}
            @value={{if @field.value @field.value null}}
          />
        {{else}}
          <CategoryChooser
            @onChange={{this.handleChange}}
            @options={{hash clearable=this.clearable}}
            @value={{if @field.value @field.value null}}
          />
        {{/if}}
      {{/if}}
    </ExpressionWrapper>
  </template>
}
