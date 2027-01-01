import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ThemeSiteSettings from "discourse/admin/components/theme-site-settings";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | ThemeSiteSettings", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.meta = document.createElement("meta");
    this.meta.name = "discourse_theme_id";
    this.meta.content = "42";
    document.head.appendChild(this.meta);

    this.site.set("user_themes", [
      { theme_id: 42, name: "Horizon", default: true },
    ]);
    pretender.get("/admin/config/customize/theme-site-settings.json", () =>
      response({
        themeable_site_settings: [],
        themes_with_site_setting_overrides: {},
      })
    );
  });

  hooks.afterEach(function () {
    this.meta.remove();
  });

  // parity: themes.pbc.theme-site-settings.current-theme-help
  test("names the current theme and links to its config page", async function (assert) {
    await render(<template><ThemeSiteSettings /></template>);

    assert
      .dom(".theme-site-settings .d-page-subheader")
      .includesText("Horizon", "names the theme in use");
    assert
      .dom(
        ".theme-site-settings .d-page-subheader a[href='/admin/customize/themes/42']"
      )
      .exists({ count: 2 }, "links the theme and its config page");
  });
});
