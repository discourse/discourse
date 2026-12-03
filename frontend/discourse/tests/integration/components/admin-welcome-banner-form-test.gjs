import { find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminWelcomeBannerForm from "discourse/admin/components/admin-welcome-banner-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import formKit from "discourse/tests/helpers/form-kit-helper";

module(
  "Integration | Component | AdminWelcomeBannerForm | new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.siteSettings.available_locales = [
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

      pretender.get(
        "/admin/config/welcome-banner/themes-with-setting.json",
        () => response({ themes: [] })
      );
      pretender.get("/admin/customize/site_texts/:key", (request) => {
        const key = request.params.key.replace(/\.json$/, "");
        return response({
          site_text: {
            id: key,
            value: `${request.queryParams.locale}: ${key}`,
          },
        });
      });
    });

    test("loads the banner texts of the locale picked", async function (assert) {
      await render(<template><AdminWelcomeBannerForm /></template>);

      const select = dSelect("[data-name='localeSelector'] .d-select");

      assert.dSelect("[data-name='localeSelector'] .d-select").hasValue("en");

      await select.open();

      assert
        .dom("[role='option'][data-value='fr'] .d-select-locale__native")
        .hasText("Français")
        .hasAttribute("lang", "fr");

      await select.select("fr");

      assert
        .form()
        .field("headerNewMembers")
        .hasValue("fr: js.welcome_banner.header.new_members");
    });

    test("names the locale picker by its field title", async function (assert) {
      await render(<template><AdminWelcomeBannerForm /></template>);

      const labelId = find(
        "[data-name='localeSelector'] .form-kit__container-title"
      ).id;

      assert
        .dom("[data-name='localeSelector'] [role='combobox']")
        .hasAttribute("aria-labelledby", new RegExp(`\\b${labelId}\\b`));
    });

    test("picks a locale through its form field", async function (assert) {
      await render(<template><AdminWelcomeBannerForm /></template>);

      await formKit().field("localeSelector").select("fr");

      assert.form().field("localeSelector").hasValue("fr");
      assert
        .form()
        .field("headerNewMembers")
        .hasValue("fr: js.welcome_banner.header.new_members");
    });
  }
);
