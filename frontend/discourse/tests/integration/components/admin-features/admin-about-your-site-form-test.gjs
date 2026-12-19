import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminAboutYourSiteForm from "discourse/admin/components/admin-about-your-site-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const ABOUT_SETTINGS = {
  title: "My forum",
  site_description: "",
  extended_site_description: "",
  short_site_description: "",
  about_banner_image: null,
  community_owner: "",
  contact_email: "",
  contact_url: "",
  site_contact_username: "",
  site_contact_group_name: "",
  company_name: "",
  company_url: "",
  about_page_extra_groups: "",
  about_page_extra_groups_initial_members: 6,
  about_page_extra_groups_order: "alphabetically",
  about_page_extra_groups_show_description: "false",
  about_page_hidden_groups: "",
};

const SAVE = ".d-floating-control-bar .btn-primary";
const DISCARD = ".d-floating-control-bar .btn-default";

module("Integration | Component | AdminAboutYourSiteForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
      this.area = queryParams.filter_area;
      return response({
        site_settings: Object.entries(ABOUT_SETTINGS).map(
          ([setting, value]) => ({ setting, value, choices: [] })
        ),
      });
    });
  });

  test("renders today's About page form", async function (assert) {
    await render(<template><AdminAboutYourSiteForm /></template>);

    assert.strictEqual(this.area, "about");
    assert.dom(".admin-config-area-about__general-settings-section").exists();
    assert.dom(".admin-config-area-about__extra-groups-section").exists();
    assert.dom("input[name='name']").hasValue("My forum");
  });

  test("shows the cards a tab asks for, as static groups", async function (assert) {
    const community = ["about", "team"];
    await render(
      <template><AdminAboutYourSiteForm @cards={{community}} /></template>
    );

    assert.dom(".admin-config-area-about__general-settings-section").exists();
    assert.dom(".admin-config-area-about__extra-groups-section").exists();
    assert.dom("[data-name='aboutPageHiddenGroups']").exists();
    assert
      .dom(".admin-config-area-about__contact-information-section")
      .doesNotExist();
    assert
      .dom(".admin-config-area-about__your-organization-section")
      .doesNotExist();
    assert.dom(".admin-config-area-card__toggle-button").doesNotExist();
  });

  test("the Organization cards save through the same banner", async function (assert) {
    let body;
    pretender.put("/admin/site_settings/bulk_update.json", (request) => {
      body = request.requestBody;
      return response({});
    });
    const organization = ["organization", "contact"];
    await render(
      <template><AdminAboutYourSiteForm @cards={{organization}} /></template>
    );

    assert
      .dom(".admin-config-area-about__general-settings-section")
      .doesNotExist();
    assert.dom(".admin-config-area-about__extra-groups-section").doesNotExist();
    await fillIn("input[name='contactEmail']", "team@example.com");
    await click(SAVE);

    assert.strictEqual(
      new URLSearchParams(body).get("settings[contact_email][value]"),
      "team@example.com"
    );
  });

  test("saves from the changes banner, in one request, instead of its own button", async function (assert) {
    let body;
    pretender.put("/admin/site_settings/bulk_update.json", (request) => {
      body = request.requestBody;
      return response({});
    });

    await render(<template><AdminAboutYourSiteForm /></template>);
    assert
      .dom(".admin-config-area-about__form .form-kit__button")
      .doesNotExist();

    await fillIn("input[name='name']", "Our forum");
    await fillIn("input[name='companyName']", "ACME");
    await click(SAVE);

    const params = new URLSearchParams(body);
    assert.strictEqual(params.get("settings[title][value]"), "Our forum");
    assert.strictEqual(params.get("settings[company_name][value]"), "ACME");
    assert.false(params.has("settings[site_description][value]"));
    assert.dom(SAVE).doesNotExist("nothing left to save");
  });

  test("discarding puts the saved values back in the form", async function (assert) {
    await render(<template><AdminAboutYourSiteForm /></template>);
    await fillIn("input[name='name']", "Our forum");
    await click(DISCARD);

    assert.dom("input[name='name']").hasValue("My forum");
  });

  test("picking a group keeps the chooser open for the next one", async function (assert) {
    this.owner.lookup("service:site").groups = [
      { id: 10, name: "support" },
      { id: 11, name: "design" },
    ];
    await render(<template><AdminAboutYourSiteForm /></template>);

    const chooser = selectKit(
      ".admin-config-area-about__extra-groups-section [data-name='aboutPageExtraGroups'] .group-chooser"
    );
    await chooser.expand();
    await chooser.selectRowByValue(11);

    assert.true(chooser.isExpanded());
    assert.dom(SAVE).exists();
  });
});
