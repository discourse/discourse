import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AutomationList from "discourse/plugins/automation/admin/components/automation-list";
import Automation from "discourse/plugins/automation/admin/models/discourse-automation-automation";

function automation(attrs = {}) {
  return Automation.create({
    id: 1,
    name: "Welcome",
    enabled: true,
    script: { id: "send_pms", templates: [], fields: [] },
    trigger: { id: "user_added_to_group", templates: [], fields: [] },
    last_updated_by: {
      username: "eviltrout",
      avatar_template: "/letter_avatar_proxy/v4/letter/e/f05b48/{size}.png",
    },
    updated_at: "2026-12-01T10:00:00Z",
    ...attrs,
  });
}

function stats(lastDay, lastWeek, lastMonth, extra = {}) {
  return {
    last_day: { total_runs: lastDay },
    last_week: { total_runs: lastWeek },
    last_month: { total_runs: lastMonth },
    ...extra,
  };
}

module("Integration | Component | AutomationList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.setupRouter();
  });

  // parity: plugin-automation.list.empty
  test("shows an empty state with a create button", async function (assert) {
    const model = { content: [] };

    await render(<template><AutomationList @model={{model}} /></template>);

    assert.dom("table.automations").doesNotExist();
    assert
      .dom(".admin-config-area-empty-list")
      .includesText("There are currently no automations configured.");
    assert
      .dom(".admin-config-area-empty-list .discourse-automation__create-btn")
      .exists();
    assert
      .dom(".d-page-subheader .discourse-automation__create-btn")
      .doesNotExist("the empty state owns the create button");
  });

  // parity: plugin-automation.list.workflows-notice
  test("recommends Workflows, linking to the upcoming change until it is on", async function (assert) {
    const model = { content: [] };

    await render(<template><AutomationList @model={{model}} /></template>);

    assert
      .dom(".automation-workflows-notice a")
      .hasAttribute(
        "href",
        "/admin/config/upcoming-changes?changeNamesFilter=enable_discourse_workflows"
      );

    this.siteSettings.enable_discourse_workflows = true;
    await render(<template><AutomationList @model={{model}} /></template>);

    assert
      .dom(".automation-workflows-notice a")
      .hasAttribute("href", "/admin/plugins/discourse-workflows/workflows");
  });

  // parity: plugin-automation.list.row
  test("lists each automation with its editor, author and edit link", async function (assert) {
    const model = {
      content: [automation(), automation({ id: 2, name: null })],
    };

    await render(<template><AutomationList @model={{model}} /></template>);

    assert.dom(".automations .d-table__row").exists({ count: 2 });
    assert.dom(".automations__name").hasText("Welcome");
    assert
      .dom(".d-table__row:nth-child(2) .automations__name")
      .hasText("Unnamed automation");
    assert
      .dom(".automations__updated-by a")
      .hasAttribute("data-user-card", "eviltrout");
    assert.dom(".automations__stats").hasText("-");
    assert.dom(".automations__last-run").includesText("-");
    assert.dom(".automations__controls a").hasText("Edit");
  });

  // parity: plugin-automation.list.runs
  test("counts runs for the shortest period with more than 10", async function (assert) {
    const model = {
      content: [
        automation({ id: 1, stats: stats(11, 30, 90) }),
        automation({ id: 2, stats: stats(5, 12, 40) }),
        automation({ id: 3, stats: stats(1, 3, 4) }),
        automation({ id: 4, stats: stats(0, 0, 0) }),
      ],
    };

    await render(<template><AutomationList @model={{model}} /></template>);

    const counts = [...document.querySelectorAll(".automations__stats")].map(
      (el) => el.textContent.trim()
    );
    assert.deepEqual(counts, ["11 today", "12 this week", "4 this month", "-"]);
  });

  // parity: plugin-automation.list.errors-link
  test("links recent errors to the logs", async function (assert) {
    const model = {
      content: [
        automation({
          stats: stats(3, 3, 3, {
            last_day: { total_runs: 3, total_errors: 2 },
            last_run_at: "2026-12-18T10:00:00Z",
          }),
        }),
      ],
    };

    await render(<template><AutomationList @model={{model}} /></template>);

    assert
      .dom(".automations__errors")
      .hasText("2 errors recently")
      .hasAttribute("href", "/logs?search=discourse-automation");
    assert.dom(".automations__last-run .relative-date").exists();
  });

  // parity: plugin-automation.list.missing-script
  // parity: plugin-automation.list.missing-trigger
  test("flags automations whose script or trigger is gone", async function (assert) {
    const model = {
      content: [
        automation({ id: 1, script: { id: "gone_script", not_found: true } }),
        automation({
          id: 2,
          name: "Other",
          trigger: { id: "gone_trigger", not_found: true },
        }),
      ],
    };

    await render(<template><AutomationList @model={{model}} /></template>);

    assert
      .dom(".d-table__row:nth-child(1) .alert-danger")
      .includesText("Couldn’t find script `gone_script` for automation");
    assert
      .dom(".d-table__row:nth-child(2) .alert-danger")
      .includesText("Couldn’t find trigger `gone_trigger` for automation");
    assert.dom(".automations__controls").exists({ count: 2 });
  });

  // parity: plugin-automation.list.toggle
  test("toggles an automation and saves the new state", async function (assert) {
    const item = automation({ enabled: false });
    const save = sinon.stub(item, "save").resolves();
    const model = { content: [item] };

    await render(<template><AutomationList @model={{model}} /></template>);
    await click(".automations__enabled .d-toggle-switch__checkbox");

    assert.true(item.enabled);
    assert.true(save.calledOnceWith({ enabled: true }));
  });

  // parity: plugin-automation.list.toggle.refused
  test("a refused change flips the switch back", async function (assert) {
    const item = automation({ enabled: false });
    sinon.stub(item, "save").rejects({
      jqXHR: { responseJSON: { errors: ["Not today"] } },
    });
    const model = { content: [item] };

    await render(
      <template><AutomationList @model={{model}} /><DialogHolder /></template>
    );
    await click(".automations__enabled .d-toggle-switch__checkbox");

    assert.dom(".dialog-body").includesText("Not today");
    assert
      .dom(".automations__enabled .d-toggle-switch__checkbox")
      .hasAria("checked", "false");
  });

  // parity: plugin-automation.list.toggle.needs-required-fields
  test("can't turn on an automation with missing required fields", async function (assert) {
    const model = {
      content: [
        automation({
          enabled: false,
          script: {
            id: "send_pms",
            templates: [
              { name: "sender", component: "user", is_required: true },
            ],
            fields: [],
          },
        }),
      ],
    };

    await render(<template><AutomationList @model={{model}} /></template>);

    assert.dom(".automations__enabled .d-toggle-switch__checkbox").isDisabled();
  });

  // parity: plugin-automation.list.delete-confirm
  test("asks before deleting an automation", async function (assert) {
    const item = automation();
    const destroyRecord = sinon.stub(item, "destroyRecord").resolves();
    const dialog = this.owner.lookup("service:dialog");
    const deleteConfirm = sinon
      .stub(dialog, "deleteConfirm")
      .callsFake(({ didConfirm }) => didConfirm());
    const model = { content: [item] };

    await render(<template><AutomationList @model={{model}} /></template>);
    await click(".automations__delete");

    assert.true(deleteConfirm.calledOnce);
    assert.true(deleteConfirm.firstCall.args[0].message.includes("Welcome"));
    assert.true(destroyRecord.calledOnce);
  });
});
