import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import Translations from "discourse/admin/components/form-template/translations";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const SOURCE = ".form-template-translations__source-locale";
const TARGET = ".form-template-translations__target-locale";

/** A locale as the site settings service lists it. */
function locale(value, nativeName, localizedName = nativeName) {
  return {
    value,
    name:
      localizedName === nativeName
        ? nativeName
        : `${localizedName} (${nativeName})`,
    native_name: nativeName,
    localized_name: localizedName,
  };
}

module(
  "Integration | Component | FormTemplate | Translations",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.siteSettings.default_locale = "en";
      this.siteSettings.available_locales = [
        locale("en", "English"),
        locale("es", "Español", "Spanish"),
        locale("fr", "Français", "French"),
      ];
      this.siteSettings.available_content_localization_locales = [
        { value: "fr" },
        { value: "es" },
      ];
      this.model = {
        locale: "en",
        items: [
          { field_id: null, attribute: "name", choice: null, source: "Bugs" },
        ],
        localizations: [
          {
            locale: "fr",
            entries: [
              {
                field_id: null,
                attribute: "name",
                choice: null,
                source: "Bugs",
                text: "Bogues",
              },
            ],
          },
        ],
      };
      this.progress = (translated) =>
        i18n("admin.form_templates.translations.progress", {
          translated,
          total: 1,
        });
    });

    test("picks the languages with the new select controls", async function (assert) {
      const model = this.model;
      await render(<template><Translations @model={{model}} /></template>);

      assert.dSelect(SOURCE).hasLabel("English");
      assert.dSelect(TARGET).hasLabel("French");

      await dSelect(TARGET).open();
      assert
        .dSelect(TARGET)
        .hasOptionNames(["French", "Spanish"])
        .hasOptionDescription("fr", this.progress(1))
        .hasOptionDescription("es", this.progress(0));

      await dSelect(TARGET).select("es");
      assert.dSelect(TARGET).hasLabel("Spanish");

      await dSelect(SOURCE).select("fr");
      assert.dSelect(SOURCE).hasLabel("French");
    });

    test("says which languages have translations to review", async function (assert) {
      const model = {
        ...this.model,
        items: [{ ...this.model.items[0], source: "Defects" }],
      };
      await render(<template><Translations @model={{model}} /></template>);
      await dSelect(TARGET).open();

      assert
        .dSelect(TARGET)
        .hasOptionDescription(
          "fr",
          i18n("admin.form_templates.translations.needs_review", { count: 1 })
        )
        .hasOptionDescription("es", this.progress(0));
    });

    test("asks for a language before any is translated", async function (assert) {
      const model = { ...this.model, localizations: [] };
      await render(<template><Translations @model={{model}} /></template>);

      assert
        .dSelect(TARGET)
        .hasPlaceholder(
          i18n("admin.form_templates.translations.choose_language")
        );
    });

    test("keeps the language when switching away from unsaved changes is cancelled", async function (assert) {
      sinon
        .stub(this.owner.lookup("service:dialog"), "yesNoConfirm")
        .callsFake(({ didCancel }) => didCancel());
      const model = this.model;
      await render(<template><Translations @model={{model}} /></template>);

      await formKit().field("item_0").fillIn("Insectes");
      await dSelect(TARGET).select("es");

      assert.dSelect(TARGET).hasLabel("French");
      assert.form().field("item_0").hasValue("Insectes");
    });
  }
);
