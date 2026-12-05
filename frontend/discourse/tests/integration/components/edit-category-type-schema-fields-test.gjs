import { hash } from "@ember/helper";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import EditCategoryTypeSchemaFields from "discourse/components/edit-category-type-schema-fields";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";

const LOCALES = [
  {
    name: "English",
    value: "en",
    native_name: "English",
    localized_name: "English",
  },
  {
    name: "French (Français)",
    value: "fr",
    native_name: "Français",
    localized_name: "French",
  },
];

/** A created category whose type has one site text. */
const CATEGORY = {
  isCreated: true,
  getType: () => ({
    configuration_schema: {
      site_texts: [{ name: "intro", label: "Intro", show_on_edit: true }],
    },
  }),
};

module(
  "Integration | Component | EditCategoryTypeSchemaFields | new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.siteSettings.available_locales = LOCALES;
    });

    test("switches the site texts' locale with the locale picker", async function (assert) {
      const switched = [];
      const switchLocale = (locale) => switched.push(locale);

      await render(
        <template>
          <Form @data={{hash site_texts=(hash intro="Hello")}} as |form|>
            <EditCategoryTypeSchemaFields
              @availableLocales={{LOCALES}}
              @category={{CATEGORY}}
              @categoryType="discussion"
              @form={{form}}
              @siteTextsLocale="en"
              @switchSiteTextsLocale={{switchLocale}}
            />
          </Form>
        </template>
      );

      const select = dSelect(".schema-site-text__locale");

      assert.dSelect(".schema-site-text__locale").hasValue("en");

      await select.open();

      assert
        .dom("[role='option'][data-value='fr'] .d-select-locale__native")
        .hasText("Français")
        .hasAttribute("lang", "fr");

      await select.select("fr");

      assert.deepEqual(switched, ["fr"]);
    });
  }
);
