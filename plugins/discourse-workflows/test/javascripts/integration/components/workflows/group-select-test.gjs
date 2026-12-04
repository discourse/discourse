import { tracked } from "@glimmer/tracking";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import GroupSelect from "discourse/plugins/discourse-workflows/admin/components/workflows/configurators/group-select";

module("Integration | Component | Workflows | GroupSelect", function (hooks) {
  setupRenderingTest(hooks);

  test("stores selected group names when configured as multiple", async function (assert) {
    this.field = tracked([]);
    this.schema = {
      type_options: {
        load_options_method: "groups",
      },
      ui: {
        control: "group_select",
        multiple: true,
      },
      control_options: {
        filterable: true,
        name_property: "name",
        value_property: "name",
      },
    };
    this.nodeDefinition = {
      identifier: "action:send_personal_message",
      metadata: {
        groups: [
          { id: 1, name: "support" },
          { id: 2, name: "moderators" },
        ],
      },
    };

    await render(
      <template>
        <GroupSelect
          @field={{this.field}}
          @fieldName="recipient_group_names"
          @nodeDefinition={{this.nodeDefinition}}
          @schema={{this.schema}}
          @supportsExpression={{false}}
        />
      </template>
    );

    const chooser = selectKit(".group-chooser");
    await chooser.expand();
    await chooser.selectRowByValue("support");

    assert.deepEqual(this.field.value, ["support"]);

    await chooser.selectRowByValue("moderators");

    assert.deepEqual(this.field.value, ["support", "moderators"]);
  });

  test("with the new select controls, several groups are held by name", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.field = tracked(["support"]);
    this.schema = {
      type_options: { load_options_method: "groups" },
      ui: { control: "group_select", multiple: true },
      control_options: { name_property: "name", value_property: "name" },
    };
    this.nodeDefinition = {
      identifier: "action:send_personal_message",
      metadata: {
        groups: [
          { id: 41, name: "support" },
          { id: 42, name: "night_riders" },
        ],
      },
    };

    await render(
      <template>
        <GroupSelect
          @field={{this.field}}
          @fieldName="recipient_group_names"
          @nodeDefinition={{this.nodeDefinition}}
          @schema={{this.schema}}
          @supportsExpression={{false}}
        />
      </template>
    );

    assert.dSelect(".d-select").hasName("support");

    await dSelect(".d-select").select("night_riders");

    assert.deepEqual(this.field.value, ["support", "night_riders"]);

    await dSelect(".d-select").remove("support");
    await dSelect(".d-select").remove("night_riders");

    assert.deepEqual(this.field.value, []);
    assert.dom(".btn").hasText("Manage groups");
  });

  test("with the new select controls, offers the groups the node answers as the group picker shows them", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.site.groups = [
      { id: 41, name: "night_riders", full_name: "Night riders" },
      { id: 42, name: "stargazers", full_name: "Stargazers" },
      { id: 43, name: "staff_only", full_name: "Staff only" },
    ];
    const requests = [];
    pretender.post(
      "/admin/plugins/discourse-workflows/dynamic-node-parameters/options.json",
      (request) => {
        requests.push(JSON.parse(request.requestBody));
        return response([
          { id: 41, name: "night_riders" },
          { id: 42, name: "stargazers" },
          { id: 44, name: "made_since_the_page_loaded" },
        ]);
      }
    );
    this.field = tracked(42);
    this.schema = {
      type_options: { load_options_method: "groups" },
      ui: { control: "group_select" },
      control_options: { name_property: "name", value_property: "id" },
    };
    this.nodeDefinition = { name: "trigger:user_added_to_group" };

    await render(
      <template>
        <GroupSelect
          @field={{this.field}}
          @fieldName="group_id"
          @nodeDefinition={{this.nodeDefinition}}
          @schema={{this.schema}}
          @supportsExpression={{false}}
        />
      </template>
    );

    assert.dSelect(".d-select").hasName("Stargazers");

    await dSelect(".d-select").open();
    assert
      .dSelect(".d-select")
      .hasOptions([44, 41, 42], "only the node's groups, by the name shown");

    await dSelect(".d-select").search("night r");
    assert.dSelect(".d-select").hasOptions([41], "full names are searched");
    await dSelect(".d-select").select(41);

    assert.strictEqual(this.field.value, 41);
    assert.strictEqual(requests.length, 1, "the node is asked once");
  });
});
