import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import AboutForm from "discourse/admin/components/admin-config-areas/about-form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const TYPES = {
  about_page_extra_groups: "group_list",
  about_page_hidden_groups: "group_list",
  about_page_extra_groups_initial_members: "integer",
  about_page_extra_groups_order: "enum",
  about_page_extra_groups_show_description: "bool",
  site_contact_group_name: "group",
  site_contact_username: "username",
};

function aboutSettings(overrides = {}) {
  const values = {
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
    ...overrides,
  };

  return Object.entries(values).map(([setting, value]) => ({
    setting,
    value,
    type: TYPES[setting] ?? "string",
    choices: [],
  }));
}

module(
  "Integration | Component | AdminConfigAreas | AboutForm",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.owner.lookup("service:site").groups = [
        { id: 0, name: "everyone" },
        { id: 10, name: "support" },
        { id: 11, name: "design" },
      ];

      this.requests = [];
      pretender.put("/admin/config/about.json", (request) => {
        this.requests.push(parsePostData(request.requestBody));
        return response({});
      });
    });

    test("one Update saves every section in one request", async function (assert) {
      const data = aboutSettings({ company_name: "ACME" });

      await render(<template><AboutForm @data={{data}} /></template>);

      assert.dom(".admin-config-area-about__form .form-kit__button").exists({
        count: 1,
      });

      await formKit().field("title").fillIn("Renamed forum");
      await formKit().field("community_owner").fillIn("ACME staff");
      await formKit().submit();

      assert.strictEqual(this.requests.length, 1);
      const [saved] = this.requests;
      assert.strictEqual(saved.general_settings.name, "Renamed forum");
      assert.strictEqual(saved.your_organization.company_name, "ACME");
      assert.strictEqual(
        saved.contact_information.community_owner,
        "ACME staff"
      );
      assert.strictEqual(saved.extra_groups.order, "alphabetically");
    });

    test("an empty group listing holds and saves no groups", async function (assert) {
      const data = aboutSettings();

      await render(<template><AboutForm @data={{data}} /></template>);

      assert.strictEqual(
        selectKit(
          ".admin-config-area-about__extra-groups-section [data-name='about_page_extra_groups'] .group-chooser"
        )
          .header()
          .value(),
        null
      );

      await formKit().submit();

      assert.strictEqual(this.requests[0].extra_groups.groups, "");
    });

    test("a group picked from an empty listing is saved alone", async function (assert) {
      const data = aboutSettings();

      await render(<template><AboutForm @data={{data}} /></template>);

      const chooser = selectKit(
        ".admin-config-area-about__extra-groups-section [data-name='about_page_extra_groups'] .group-chooser"
      );
      await chooser.expand();
      await chooser.selectRowByValue(11);
      await formKit().submit();

      assert.strictEqual(this.requests[0].extra_groups.groups, "11");
    });

    test("saved groups are kept", async function (assert) {
      const data = aboutSettings({ about_page_extra_groups: "10|11" });

      await render(<template><AboutForm @data={{data}} /></template>);
      await formKit().submit();

      assert.strictEqual(this.requests[0].extra_groups.groups, "10|11");
    });

    // parity: about.save.refused
    test("a refused save says why and keeps what was typed", async function (assert) {
      pretender.put("/admin/config/about.json", () =>
        response(422, { errors: ["Not like this"] })
      );
      const alert = sinon.stub(this.owner.lookup("service:dialog"), "alert");

      const data = aboutSettings();
      await render(<template><AboutForm @data={{data}} /></template>);
      await formKit().field("title").fillIn("Renamed forum");
      await formKit().submit();

      assert.strictEqual(
        String(alert.firstCall.args[0]),
        "An error occurred: Not like this"
      );
      assert.dom("[name=title]").hasValue("Renamed forum");
    });
  }
);
