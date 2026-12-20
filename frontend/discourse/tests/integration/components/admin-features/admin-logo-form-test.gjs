import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AdminLogoForm from "discourse/admin/components/admin-logo-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const field = (name) => `.form-kit__container[data-name='${name}']`;

module("Integration | Component | AdminLogoForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [] })
    );
    pretender.put("/admin/config/logo.json", ({ requestBody }) => {
      this.saved = new URLSearchParams(requestBody);
      return response({ success: "OK" });
    });
  });

  test("the logo section shows the site's logos and icons", async function (assert) {
    await render(<template><AdminLogoForm @section="logo" /></template>);

    assert.dom(`.admin-logo-form__logos-section ${field("logo")}`).exists();
    assert
      .dom(`.admin-logo-form__logos-section ${field("logo_small")}`)
      .exists();
    assert.dom(`.admin-logo-form__icons-section ${field("favicon")}`).exists();
    assert.dom(field("mobile_logo")).doesNotExist();
    assert.dom(field("digest_logo")).doesNotExist();
    assert
      .dom(".form-kit__container-optional")
      .doesNotExist("card forms don't mark fields optional");
  });

  test("the mobile section shows the mobile logo and app icons", async function (assert) {
    await render(<template><AdminLogoForm @section="mobile" /></template>);

    const app = ".admin-logo-form__installed-app-section";
    assert
      .dom(`.admin-logo-form__mobile-logo-section ${field("mobile_logo")}`)
      .exists();
    assert.dom(`${app} ${field("manifest_icon")}`).exists();
    assert.dom(`${app} ${field("manifest_screenshots")}`).exists();
    assert.dom(`${app} ${field("apple_touch_icon")}`).exists();
    assert.dom(field("logo")).doesNotExist();
  });

  test("the email and social section shows the digest and sharing images", async function (assert) {
    await render(
      <template><AdminLogoForm @section="email-and-social" /></template>
    );

    assert
      .dom(`.admin-logo-form__email-section ${field("digest_logo")}`)
      .exists();
    assert
      .dom(`.admin-logo-form__social-media-section ${field("opengraph_image")}`)
      .exists();
    assert
      .dom(
        `.admin-logo-form__social-media-section ${field("x_summary_large_image")}`
      )
      .exists();
    assert.dom(field("logo")).doesNotExist();
  });

  test("saving a section keeps the other sections' settings", async function (assert) {
    this.siteSettings.logo = "/uploads/logo.png";
    this.siteSettings.mobile_logo = "/uploads/mobile.png";
    sinon.stub(
      this.owner.lookup("service:site-setting-change-tracker"),
      "refreshPage"
    );

    await render(<template><AdminLogoForm @section="mobile" /></template>);
    await click(".form-kit__button.btn-primary");

    assert.strictEqual(this.saved.get("logo"), "/uploads/logo.png");
    assert.strictEqual(this.saved.get("mobile_logo"), "/uploads/mobile.png");
  });
});
