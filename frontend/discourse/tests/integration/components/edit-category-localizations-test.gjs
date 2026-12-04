import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import EditCategoryLocalizations from "discourse/admin/components/edit-category-localizations";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { NO_VALUE_OPTION } from "discourse/ui-kit/d-native-select";

module("Integration | Component | EditCategoryLocalizations", function (hooks) {
  setupRenderingTest(hooks);

  test("source language can be cleared", async function (assert) {
    this.siteSettings.available_content_localization_locales = [
      { value: "en" },
    ];
    this.siteSettings.available_locales = [
      { value: "en", name: "English" },
      { value: "ja", name: "Japanese" },
    ];
    const data = { locale: "en", localizations: [] };

    await render(
      <template>
        <Form @data={{data}} as |form|>
          <EditCategoryLocalizations
            @form={{form}}
            @selectedTab="localizations"
            @transientData={{data}}
          />
        </Form>
      </template>
    );

    assert
      .dom(".edit-category-tab-localizations")
      .hasClass("form-kit__section", "the panel uses FormKit section spacing");
    await formKit().field("locale").select(NO_VALUE_OPTION);
    assert.form().field("locale").hasValue(NO_VALUE_OPTION);
  });

  test("with the new select controls, names languages as the language picker does", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.siteSettings.available_content_localization_locales = [
      { value: "fr" },
    ];
    this.siteSettings.available_locales = [
      {
        value: "fr",
        name: "French (Français)",
        localized_name: "French",
        native_name: "Français",
      },
      {
        value: "ja",
        name: "Japanese (日本語)",
        localized_name: "Japanese",
        native_name: "日本語",
      },
    ];
    const data = {
      locale: null,
      localizations: [
        { locale: "ja", name: "科学" },
        { locale: "tlh", name: "QeD" },
      ],
    };

    await render(
      <template>
        <Form @data={{data}} as |form|>
          <EditCategoryLocalizations
            @form={{form}}
            @selectedTab="localizations"
            @transientData={{data}}
          />
        </Form>
      </template>
    );

    assert
      .dSelect("[data-name='localizations.1.locale'] .d-select")
      .hasLabel("tlh", "a language the site no longer knows shows its code");

    const language = dSelect(".form-kit__field[data-name='locale'] .d-select");
    await language.open();
    assert
      .dom("[role='option'][data-value='fr'] [lang='fr']")
      .hasText("Français");
    assert
      .dSelect(".form-kit__field[data-name='locale'] .d-select")
      .hasOptions(
        ["fr", "ja", "tlh"],
        "the supported languages, and those already translated to"
      );
    await language.select("fr");
    assert.form().field("locale").hasValue("fr");
  });
});
