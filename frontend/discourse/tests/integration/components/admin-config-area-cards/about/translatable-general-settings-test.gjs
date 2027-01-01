import { click, fillIn, render, select } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreasAboutTranslatableGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/translatable-general-settings";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";

const PICKER = ".admin-config-area-about__locale-selector-dropdown";

module(
  "Integration | Component | AdminConfigAreaCards | About | TranslatableGeneralSettings",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.default_locale = "en";
      this.siteSettings.content_localization_supported_locales = "ja";
      this.siteSettings.available_locales = [
        { name: "English", value: "en" },
        { name: "Français", value: "fr" },
        { name: "日本語", value: "ja" },
      ];
      this.data = { title: "My community", site_description: "A summary" };
    });

    test("in the default locale, the settings fields of the form", async function (assert) {
      this.siteSettings.content_localization_enabled = false;
      const data = this.data;

      await render(
        <template>
          <Form @data={{data}} as |form formData|>
            <AdminConfigAreasAboutTranslatableGeneralSettings
              @data={{formData}}
              @form={{form}}
            />
          </Form>
        </template>
      );

      assert.form().field("title").hasValue("My community");
      assert.form().field("site_description").hasValue("A summary");
      assert.dom("[data-name='extended_site_description']").exists();
      assert.dom("[data-name='short_site_description']").exists();
      assert.dom("[data-name='about_banner_image']").exists();
      assert.dom(PICKER).doesNotExist("no language picker");
      assert.dom(".admin-config-area-about__save-translation").doesNotExist();
    });

    test("another language's translations load into their own fields and save on their own", async function (assert) {
      this.siteSettings.content_localization_enabled = true;
      const data = this.data;
      pretender.get("/admin/config/about/localizations.json", (request) => {
        assert.step(`load ${request.queryParams.locale}`);
        return response({
          localizations: {
            title: { value: "私のコミュニティ" },
            site_description: { value: "概要" },
          },
        });
      });
      let saved;
      pretender.put("/admin/config/about/localizations.json", (request) => {
        saved = parsePostData(request.requestBody);
        return response({});
      });

      await render(
        <template>
          <Form @data={{data}} as |form formData|>
            <AdminConfigAreasAboutTranslatableGeneralSettings
              @data={{formData}}
              @form={{form}}
            />
          </Form>
        </template>
      );

      assert
        .dom(`${PICKER} option`)
        .exists({ count: 2 }, "the default and supported locales");
      assert.dom(PICKER).hasValue("en");

      await select(PICKER, "ja");

      assert.verifySteps(["load ja"]);
      assert
        .form()
        .field("about_translation.title")
        .hasValue("私のコミュニティ");
      assert
        .form()
        .field("about_translation.site_description")
        .hasValue("概要");
      assert
        .dom("[data-name='about_translation.extended_site_description']")
        .exists();
      assert.dom("[data-name='short_site_description']").doesNotExist();
      assert.dom("[data-name='about_banner_image']").doesNotExist();
      assert.dom("[data-name='title']").doesNotExist("default value hidden");

      await fillIn("input[name='about_translation.title']", "コミュニティ");
      await click(".admin-config-area-about__save-translation");

      assert.strictEqual(saved.locale, "ja");
      assert.deepEqual(saved.general_settings, {
        name: "コミュニティ",
        summary: "概要",
        extended_description: "",
      });

      await select(PICKER, "en");

      assert.form().field("title").hasValue("My community", "default again");
    });
  }
);
