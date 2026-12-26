import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreasAboutForm from "discourse/admin/components/admin-config-areas/about-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const ABOUT_SETTINGS = [
  "title",
  "site_description",
  "extended_site_description",
  "short_site_description",
  "about_banner_image",
  "community_owner",
  "contact_email",
  "contact_url",
  "site_contact_username",
  "site_contact_group_name",
  "company_name",
  "company_url",
  "about_page_extra_groups",
  "about_page_extra_groups_initial_members",
  "about_page_extra_groups_order",
  "about_page_extra_groups_show_description",
];

module(
  "Integration | Component | AdminConfigAreas | AboutForm",
  function (hooks) {
    setupRenderingTest(hooks);

    test("fills the general settings from the about settings", async function (assert) {
      const data = ABOUT_SETTINGS.map((setting) => ({
        setting,
        value: "",
        choices: [],
      }));
      data[0].value = "My community";

      await render(
        <template><AdminConfigAreasAboutForm @data={{data}} /></template>
      );

      assert.dom(".admin-config-area-about__general-settings-section").exists();
      assert
        .form(".admin-config-area-about__general-settings-section form")
        .field("name")
        .hasValue("My community");
    });

    test("today's About page keeps its cards collapsible", async function (assert) {
      const data = ABOUT_SETTINGS.map((setting) => ({
        setting,
        value: "",
        choices: [],
      }));

      await render(
        <template><AdminConfigAreasAboutForm @data={{data}} /></template>
      );

      assert
        .dom(
          ".admin-config-area-about__general-settings-section .admin-config-area-card__toggle-button"
        )
        .exists();
      assert
        .dom(
          ".admin-config-area-about__extra-groups-section .admin-config-area-card__toggle-button"
        )
        .exists();
    });
  }
);
