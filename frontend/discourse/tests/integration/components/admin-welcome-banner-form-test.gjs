import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminWelcomeBannerForm from "discourse/admin/components/admin-welcome-banner-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";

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
});
