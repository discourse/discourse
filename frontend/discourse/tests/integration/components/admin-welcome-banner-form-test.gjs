import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminWelcomeBannerForm from "discourse/admin/components/admin-welcome-banner-form";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

module("Integration | Component | AdminWelcomeBannerForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.requests = [];
    const track = (request) => {
      this.requests.push({
        method: request.method,
        url: request.url,
        body: request.requestBody,
      });
      return response({ success: "OK" });
    };

    pretender.get("/admin/config/welcome-banner/themes-with-setting.json", () =>
      response({
        themes: [
          { id: 1, name: "Horizon", enable_welcome_banner: true },
          { id: 2, name: "Foundation", enable_welcome_banner: false },
        ],
      })
    );
    pretender.get("/admin/customize/site_texts/:id", (request) => {
      const id = request.params.id.replace(/\.json$/, "");
      return response({ site_text: { id, value: `Default ${id}` } });
    });
    pretender.put("/admin/themes/:id/site-setting", track);
    pretender.put("/admin/customize/site_texts/:id", track);
    pretender.put("/admin/site_settings/:id", track);
  });

  // parity: welcome-banner.enabled-themes
  test("preselects the themes with the welcome banner on and saves the toggle per theme", async function (assert) {
    await render(<template><AdminWelcomeBannerForm /></template>);

    assert
      .dom(".d-multi-select-trigger__selected-item")
      .exists({ count: 1 })
      .hasText("Horizon");

    await click(".d-multi-select-trigger__remove-selection-icon");
    await formKit().submit();

    const themeUpdates = this.requests
      .filter((r) => r.url.endsWith("/site-setting"))
      .map((r) => `${r.url} ${decodeURIComponent(r.body)}`)
      .sort();

    assert.deepEqual(themeUpdates, [
      "/admin/themes/1/site-setting name=enable_welcome_banner&value=false",
      "/admin/themes/2/site-setting name=enable_welcome_banner&value=false",
    ]);
    assert.false(
      this.requests.some((r) => r.url.startsWith("/admin/site_settings/")),
      "unchanged site settings are not saved"
    );
  });

  // parity: welcome-banner.texts
  test("saves a changed banner text as a site text override for the current locale and reloads", async function (assert) {
    const refreshPage = sinon.stub(
      this.owner.lookup("service:site-setting-change-tracker"),
      "refreshPage"
    );
    await render(<template><AdminWelcomeBannerForm /></template>);

    await formKit().field("headerNewMembers").fillIn("Welcome aboard");
    await formKit().submit();

    const textUpdates = this.requests.filter((r) =>
      r.url.startsWith("/admin/customize/site_texts/")
    );
    assert.strictEqual(textUpdates.length, 1);
    assert.strictEqual(
      textUpdates[0].url,
      "/admin/customize/site_texts/js.welcome_banner.header.new_members?locale=en"
    );
    assert.true(
      decodeURIComponent(textUpdates[0].body).includes(
        "site_text[value]=Welcome+aboard"
      )
    );
    assert.true(refreshPage.calledOnce, "reloads to show the new texts");
  });

  // parity: welcome-banner.settings
  test("saves the look and place of the banner as site settings", async function (assert) {
    await render(<template><AdminWelcomeBannerForm /></template>);
    await formKit().field("welcomeBannerTextColor").fillIn("ff0000");
    await formKit().field("welcomeBannerPageVisibility").select("all_pages");
    await formKit().field("welcomeBannerLocation").select("below_site_header");
    await formKit().submit();

    assert.deepEqual(
      this.requests
        .filter(({ url }) => url.startsWith("/admin/site_settings/"))
        .map(({ body }) => decodeURIComponent(body)),
      [
        "welcome_banner_text_color=#ff0000",
        "welcome_banner_location=below_site_header",
        "welcome_banner_page_visibility=all_pages",
      ]
    );
  });

  // parity: welcome-banner.save.refused
  test("says why a change was refused", async function (assert) {
    pretender.put("/admin/site_settings/welcome_banner_location", () =>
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
    assert
      .form()
      .field("headerNewMembers")
      .hasValue("Default js.welcome_banner.header.new_members");
  });

  // parity: welcome-banner.image.remove
  test("removing the image saves an empty one", async function (assert) {
    this.siteSettings.welcome_banner_image = "/images/banner.png";
    await render(<template><AdminWelcomeBannerForm /></template>);
    await click(".file-uploader__controls .btn-danger");
    await formKit().submit();

    assert.deepEqual(
      this.requests
        .filter(({ url }) => url.startsWith("/admin/site_settings/"))
        .map(({ url, body }) => `${url} ${body}`),
      ["/admin/site_settings/welcome_banner_image welcome_banner_image="]
    );
  });

  // parity: welcome-banner.texts.clear
  test("clearing a text goes back to the default", async function (assert) {
    sinon.stub(
      this.owner.lookup("service:site-setting-change-tracker"),
      "refreshPage"
    );
    pretender.delete("/admin/customize/site_texts/:id", (request) => {
      assert.step(request.params.id);
      return response({ site_text: {} });
    });
    await render(<template><AdminWelcomeBannerForm /></template>);
    await formKit().field("subheaderLoggedInMembers").fillIn("");
    await formKit().submit();

    assert.verifySteps(["js.welcome_banner.subheader.logged_in_members"]);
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

    // parity: welcome-banner.enabled-themes.pick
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
