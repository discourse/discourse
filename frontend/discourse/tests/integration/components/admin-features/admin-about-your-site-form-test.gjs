import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminAboutYourSiteForm from "discourse/admin/components/admin-about-your-site-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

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
};

module("Integration | Component | AdminAboutYourSiteForm", function (hooks) {
  setupRenderingTest(hooks);

  test("renders today's About page form", async function (assert) {
    let area;
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
      area = queryParams.filter_area;
      return response({
        site_settings: Object.entries(ABOUT_SETTINGS).map(
          ([setting, value]) => ({ setting, value, choices: [] })
        ),
      });
    });

    await render(<template><AdminAboutYourSiteForm /></template>);

    assert.strictEqual(area, "about");
    assert.dom(".admin-config-area-about__general-settings-section").exists();
    assert.dom(".admin-config-area-about__extra-groups-section").exists();
    assert.dom("input[name='name']").hasValue("My forum");
  });
});
