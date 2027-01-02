import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminWelcomeBannerForm from "discourse/admin/components/admin-welcome-banner-form";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

module("Integration | Component | AdminWelcomeBannerForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.welcome_banner_location = "above_topic_content";
    this.siteSettings.welcome_banner_page_visibility = "top_menu_pages";

    this.writes = [];
    pretender.get("/admin/config/welcome-banner/themes-with-setting.json", () =>
      response({
        themes: [
          { id: 1, name: "Foundation", enable_welcome_banner: true },
          { id: 2, name: "Horizon", enable_welcome_banner: false },
        ],
      })
    );
    pretender.get("/admin/customize/site_texts/:id", (request) =>
      response({
        site_text: {
          id: request.params.id.replace(/\.json$/, ""),
          value: "Hi",
        },
      })
    );
    pretender.put("/admin/site_settings/bulk_update.json", (request) => {
      this.writes.push(["settings", parsePostData(request.requestBody)]);
      return this.settingsResponse ?? response({});
    });
    pretender.put("/admin/customize/site_texts/bulk.json", (request) => {
      this.writes.push([
        "texts",
        Object.fromEntries(new URLSearchParams(request.requestBody)),
      ]);
      return response({ success: "OK" });
    });
    pretender.put("/admin/customize/site_texts/:id", (request) => {
      this.writes.push(["text", request.params.id]);
      return response({ site_text: {} });
    });
    pretender.put("/admin/themes/:id/site-setting", (request) => {
      this.writes.push(["theme", request.params.id]);
      return response({});
    });
  });

  // parity: welcome-banner.settings
  test("saves the changed settings in one request and leaves unchanged themes alone", async function (assert) {
    await render(<template><AdminWelcomeBannerForm /></template>);

    await formKit().field("welcomeBannerLocation").select("below_site_header");
    await formKit().field("welcomeBannerPageVisibility").select("homepage");
    await formKit().submit();

    assert.deepEqual(this.writes, [
      [
        "settings",
        {
          settings: {
            "welcome_banner_location.value": "below_site_header",
            "welcome_banner_page_visibility.value": "homepage",
          },
        },
      ],
    ]);
  });

  test("stops before the texts when the settings are refused", async function (assert) {
    this.settingsResponse = response(422, { errors: ["Invalid value"] });

    await render(<template><AdminWelcomeBannerForm /></template>);

    await formKit().field("welcomeBannerLocation").select("below_site_header");
    await formKit().field("headerNewMembers").fillIn("Hello");
    await formKit().submit();

    assert.deepEqual(
      this.writes.map(([kind]) => kind),
      ["settings"]
    );
  });

  // parity: welcome-banner.texts.clear
  test("saves the changed texts in one request, a cleared one reverting", async function (assert) {
    const refreshPage = sinon.stub(
      this.owner.lookup("service:site-setting-change-tracker"),
      "refreshPage"
    );
    await render(<template><AdminWelcomeBannerForm /></template>);

    await formKit().field("headerNewMembers").fillIn("Hello");
    await formKit().field("subheaderLoggedInMembers").fillIn("");
    await formKit().submit();

    assert.deepEqual(this.writes, [
      [
        "texts",
        {
          locale: "en",
          "site_texts[js.welcome_banner.header.new_members]": "Hello",
          "site_texts[js.welcome_banner.subheader.logged_in_members]": "",
        },
      ],
    ]);
    assert.true(refreshPage.calledOnce, "reloads to show the new texts");
  });

  test("groups its fields in cards without optional marks", async function (assert) {
    await render(<template><AdminWelcomeBannerForm /></template>);

    assert
      .dom(".admin-welcome-banner-form .admin-config-area-card")
      .exists({ count: 2 }, "a display card and a text card");
    assert.dom(".form-kit__container-optional").doesNotExist();
  });

  // parity: welcome-banner.save.refused
  test("says why a change was refused", async function (assert) {
    pretender.put("/admin/site_settings/bulk_update.json", () =>
      response(422, { errors: ["Not there"] })
    );
    await render(
      <template><AdminWelcomeBannerForm /><DialogHolder /></template>
    );
    await formKit().field("welcomeBannerLocation").select("below_site_header");
    await formKit().submit();

    assert.dom(".dialog-body").includesText("Not there");
  });

  // parity: welcome-banner.themes.load-failed
  test("the rest can be edited when the themes can't be loaded", async function (assert) {
    pretender.get("/admin/config/welcome-banner/themes-with-setting.json", () =>
      response(500, { errors: ["No themes today"] })
    );
    await render(
      <template><AdminWelcomeBannerForm /><DialogHolder /></template>
    );

    assert.dom(".dialog-body").includesText("No themes today");
    assert.form().field("headerNewMembers").hasValue("Hi");
  });

  // parity: welcome-banner.image.remove
  test("removing the image saves an empty one", async function (assert) {
    this.siteSettings.welcome_banner_image = "/images/banner.png";
    await render(<template><AdminWelcomeBannerForm /></template>);
    await click(".file-uploader__controls .btn-danger");
    await formKit().submit();

    assert.deepEqual(this.writes, [
      ["settings", { settings: { "welcome_banner_image.value": "" } }],
    ]);
  });
});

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
