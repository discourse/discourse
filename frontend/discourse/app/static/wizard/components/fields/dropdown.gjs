import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { action, set } from "@ember/object";
import { service } from "@ember/service";
import ColorPalettes from "discourse/select-kit/components/color-palettes";
import ComboBox from "discourse/select-kit/components/combo-box";
import FontSelector from "discourse/select-kit/components/font-selector";
import HomepageStyleSelector from "discourse/select-kit/components/homepage-style-selector";
import { Choice } from "discourse/static/wizard/models/wizard";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import { i18n } from "discourse-i18n";

export default class Dropdown extends Component {
  @service siteSettings;

  constructor() {
    super(...arguments);

    if (this.args.field.id === "color_scheme") {
      for (let choice of this.args.field.choices) {
        if (choice?.data?.colors) {
          set(choice, "colors", choice.data.colors);
        }
      }
    }

    if (
      this.args.field.id === "body_font" ||
      this.args.field.id === "site_font"
    ) {
      for (let choice of this.args.field.choices) {
        set(choice, "classNames", `body-font-${choice.id.replace(/_/g, "-")}`);
      }
    }

    if (this.args.field.id === "heading_font") {
      for (let choice of this.args.field.choices) {
        set(
          choice,
          "classNames",
          `heading-font-${choice.id.replace(/_/g, "-")}`
        );
      }
    }

    if (this.args.field.id === "homepage_style") {
      // These are the 3 supported options for the wizard, but admins can
      // configure other options too. See also Wizard::Builder
      if (
        !["hot", "latest", "category_boxes"].includes(this.args.field.value)
      ) {
        let type, landingPage;
        if (
          this.args.field.value.includes("category") ||
          this.args.field.value.includes("categories")
        ) {
          type = i18n("wizard.homepage_choices.style_type.categories");
          landingPage = i18n(`wizard.top_menu_items.categories`);
        } else {
          type = i18n(`wizard.homepage_choices.style_type.topics`);
          landingPage = i18n(`wizard.top_menu_items.${this.args.field.value}`);
        }

        this.args.field.choices.push(
          new Choice({
            id: this.args.field.value,
            label: i18n("wizard.homepage_choices.custom.label"),
            description: i18n("wizard.homepage_choices.custom.description", {
              type,
              landingPage: landingPage.toLowerCase(),
            }),
          })
        );
      }
    }

    if (this.args.field.id === "default_locale") {
      this.args.field.choices = this.siteSettings.available_locales.map(
        (locale) =>
          new Choice({
            id: locale.value,
            label: locale.name,
          })
      );
    }
  }

  get component() {
    switch (this.args.field.id) {
      case "color_scheme":
        return ColorPalettes;
      case "body_font":
      case "heading_font":
      case "site_font":
        return FontSelector;
      case "homepage_style":
        return HomepageStyleSelector;
      default:
        return ComboBox;
    }
  }

  /** Under the flag, a field with no picker of its own gets the new select. */
  get usesNewSelect() {
    return (
      this.siteSettings.enable_new_select_controls &&
      this.component === ComboBox
    );
  }

  /** Under the flag, the site's language is picked from its locales. */
  get usesLocaleSelect() {
    return this.usesNewSelect && this.args.field.id === "default_locale";
  }

  keyPress(event) {
    event.stopPropagation();
  }

  @action
  onChangeValue(value) {
    set(this.args.field, "value", value);
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.usesLocaleSelect}}
      <DSelectLocale
        class="wizard-container__dropdown"
        @clearMode="never"
        @id={{@field.id}}
        @onChange={{this.onChangeValue}}
        @texts={{hash ariaLabel=@field.label}}
        @value={{@field.value}}
      />
    {{else if this.usesNewSelect}}
      <DSelect
        class="wizard-container__dropdown"
        @descriptionField="description"
        @iconField="icon"
        @id={{@field.id}}
        @labelField="label"
        @onChange={{this.onChangeValue}}
        @options={{@field.choices}}
        @texts={{hash ariaLabel=@field.label}}
        @value={{@field.value}}
        @valueField="id"
      />
    {{else}}
      {{component
        this.component
        class="wizard-container__dropdown"
        value=@field.value
        content=@field.choices
        nameProperty="label"
        onChange=this.onChangeValue
        tabindex="9"
        options=(hash translatedNone=false)
      }}
    {{/if}}
  </template>
}
