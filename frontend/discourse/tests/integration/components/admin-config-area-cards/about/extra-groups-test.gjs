import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

const SETTING_FIELDS = [
  "about_page_extra_groups",
  "about_page_extra_groups_initial_members",
  "about_page_extra_groups_order",
  "about_page_extra_groups_show_description",
];

module(
  "Integration | Component | AdminConfigAreaCards | About | ExtraGroups | settings form",
  function (hooks) {
    setupRenderingTest(hooks);

    test("with @form, renders settings fields of that form", async function (assert) {
      const data = {
        about_page_extra_groups: [],
        about_page_extra_groups_initial_members: 6,
        about_page_extra_groups_order: "alphabetically",
        about_page_extra_groups_show_description: true,
      };
      const settings = [
        {
          setting: "about_page_extra_groups_order",
          choices: ["order of creation", "alphabetically"],
        },
      ];

      await render(
        <template>
          <Form @data={{data}} as |form|>
            <AdminConfigAreasAboutExtraGroups
              @form={{form}}
              @settings={{settings}}
            />
          </Form>
        </template>
      );

      for (const name of SETTING_FIELDS) {
        assert.dom(`[data-name='${name}']`).exists(`${name} field`);
      }
      assert
        .form()
        .field("about_page_extra_groups_initial_members")
        .hasValue("6");
      assert
        .form()
        .field("about_page_extra_groups_order")
        .hasValue("alphabetically");
      assert
        .form()
        .field("about_page_extra_groups_show_description")
        .hasValue(true);
      assert
        .dom("[data-name='aboutPageExtraGroups']")
        .doesNotExist("no own field names");
      assert.dom("form").exists({ count: 1 }, "no form of its own");
      assert.dom(".form-kit__button.btn-primary").doesNotExist("no Update");
    });

    test("without @form, its own form and Update button as before", async function (assert) {
      const extraGroups = {
        aboutPageExtraGroups: { value: "" },
        aboutPageExtraGroupsInitialMembers: { value: 6 },
        aboutPageExtraGroupsOrder: {
          value: "alphabetically",
          choices: ["order of creation", "alphabetically"],
        },
        aboutPageExtraGroupsShowDescription: { value: "true" },
      };

      await render(
        <template>
          <AdminConfigAreasAboutExtraGroups
            @extraGroups={{extraGroups}}
            @setGlobalSavingStatus={{noop}}
          />
        </template>
      );

      assert.form().field("aboutPageExtraGroupsInitialMembers").hasValue("6");
      assert
        .form()
        .field("aboutPageExtraGroupsOrder")
        .hasValue("alphabetically");
      assert
        .dom("[data-name='about_page_extra_groups']")
        .doesNotExist("no setting names");
      assert.dom(".form-kit__button.btn-primary").exists("Update");
    });
  }
);

function noop() {}
