import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminWelcomeBannerForm from "discourse/admin/components/admin-welcome-banner-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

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

      await select.select("fr");

      assert.form().field("localeSelector").hasValue("fr");
      assert
        .form()
        .field("headerNewMembers")
        .hasValue("fr: js.welcome_banner.header.new_members");
    });

    test("picks the themes that show the banner", async function (assert) {
      pretender.get(
        "/admin/config/welcome-banner/themes-with-setting.json",
        () =>
          response({
            themes: [
              { id: 1, name: "Foundation", enable_welcome_banner: true },
              { id: 2, name: "Horizon", enable_welcome_banner: false },
              { id: 3, name: "Gothic", enable_welcome_banner: false },
            ],
          })
      );

      await render(<template><AdminWelcomeBannerForm /></template>);

      const themes = dSelect("[data-name='enabledThemes'] .d-select");
      assert
        .dSelect(themes)
        .hasChips([1], "the themes with the banner on are held");

      await themes.search("hor");
      assert.dSelect(themes).hasOption(2);
      assert.dSelect(themes).hasNoOption(3, "the search filters by name");

      await themes.select(2);
      await themes.remove(1);
      assert
        .dSelect(themes)
        .hasChipNames(["Horizon"], "the form holds the picked themes");
    });
  }
);
