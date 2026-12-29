import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { categoryColorError } from "discourse/admin/lib/category-style-validation";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import FKErrors from "discourse/form-kit/components/fk/errors";
import { uniqueItemsFromArray } from "discourse/lib/array-tools";
import { categoryTextColor } from "discourse/lib/category-type-utils";
import { isValidHex } from "discourse/lib/color-transformations";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default class CategoryColorField extends Component {
  @service site;
  @service siteSettings;

  @tracked isEditing = false;

  get backgroundColors() {
    return uniqueItemsFromArray(
      this.siteSettings.category_colors
        .split("|")
        .filter(Boolean)
        .concat(this.site.categoriesList.map((category) => category.color))
        .map((color) => color.toUpperCase())
    );
  }

  get usedBackgroundColors() {
    return this.site.categoriesList
      .filter((category) => category.id !== this.args.category.id)
      .map((category) => category.color.toUpperCase());
  }

  @action
  async setColor(value, { set }) {
    const color = value?.replace(/^#/, "") ?? "";
    await set("color", color);
    if (this.args.category.id == null && !this.args.data.colorEdited) {
      await set("colorEdited", true);
    }

    if (isValidHex(color)) {
      if (!this.args.data.textColorEdited) {
        await set("text_color", categoryTextColor(color));
      }
      this.args.onRevalidate?.();
    }
  }

  @action
  finishEditing() {
    this.isEditing = false;
    this.args.onRevalidate?.();
  }

  <template>
    <@form.Field
      class={{if @compact "category-name-style__color"}}
      @format={{unless @compact "max"}}
      @name="color"
      @onSet={{this.setColor}}
      @showTitle={{not @compact}}
      @title={{i18n "category.background_color"}}
      @type="color"
      as |field|
    >
      {{#let
        (if
          (and @compact (not this.isEditing)) (categoryColorError field.value)
        )
        as |error|
      }}
        <field.Control
          aria-describedby={{if error field.errorId field.describedBy}}
          aria-invalid={{if (or error field.error) "true"}}
          aria-label={{if @compact field.title}}
          @collapseSwatches={{true}}
          @collapseSwatchesLabel={{i18n "category.color_palette"}}
          @colors={{this.backgroundColors}}
          @fallbackValue={{@category.color}}
          @usedColors={{this.usedBackgroundColors}}
          {{on "focus" (fn (mut this.isEditing) true)}}
          {{on "blur" this.finishEditing}}
        >
          <:prefix>
            {{#if error}}
              <DTooltip role="presentation">
                <:trigger>
                  <DButton
                    class="btn-transparent category-name-style__color-warning"
                    @icon="triangle-exclamation"
                    @translatedAriaLabel={{error}}
                  />
                </:trigger>
                <:content>{{error}}</:content>
              </DTooltip>
            {{else}}
              #
            {{/if}}
          </:prefix>
        </field.Control>
        {{#if error}}
          <FKErrors
            class="sr-only"
            @error={{hash messages=(array error)}}
            @id={{field.errorId}}
          />
        {{/if}}
      {{/let}}
    </@form.Field>
  </template>
}
