import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Automation | Admin editor", function (needs) {
  needs.user({ admin: true });
  needs.settings({ discourse_automation_enabled: true });

  let saved, triggered, refuse;

  needs.hooks.beforeEach(() => {
    saved = [];
    triggered = 0;
    refuse = false;
  });

  needs.pretender((server, helper) => {
    const scriptables = [
      { id: "banner_topic", name: "Banner topic" },
      { id: "pin_topic", name: "Pin topic" },
    ];

    server.get("/admin/plugins/automation.json", () =>
      helper.response({ id: "automation", name: "automation", enabled: true })
    );
    server.get("/admin/plugins/automation/scriptables.json", () =>
      helper.response({ scriptables })
    );
    server.get("/admin/plugins/automation/triggerables.json", () =>
      helper.response({
        triggerables: [
          { id: "point_in_time", name: "Point in time" },
          { id: "recurring", name: "Recurring" },
        ],
      })
    );
    server.get("/admin/plugins/automation/automations.json", () =>
      helper.response({ automations: [] })
    );
    server.get("/admin/plugins/automation/automations/1.json", () =>
      helper.response({
        automation: {
          id: 1,
          name: "Announce",
          enabled: true,
          next_pending_automation_at: "2030-01-02T10:00:00Z",
          script: { id: "banner_topic", templates: [], fields: [] },
          trigger: {
            id: "point_in_time",
            templates: [],
            fields: [],
            settings: { manual_trigger: true },
          },
        },
      })
    );
    server.put("/admin/plugins/automation/automations/1.json", (request) => {
      saved.push(JSON.parse(request.requestBody).automation);
      return helper.response({});
    });
    server.post("/automations/1/trigger.json", () => {
      triggered++;
      return refuse
        ? helper.response(422, { errors: ["Nothing to announce"] })
        : helper.response({});
    });
  });

  // parity: plugin-automation.editor.trigger-now
  // parity: plugin-automation.editor.trigger-now.refused
  test("runs an automation by hand after asking", async function (assert) {
    await visit("/admin/plugins/automation/automation/1");
    assert.dom(".next-trigger").includesText("January 2, 2030");

    await click(".trigger-now-btn");
    assert.strictEqual(triggered, 0);
    await click(".dialog-footer .btn-primary");
    assert.strictEqual(triggered, 1);
    assert.dom(".alert-error").doesNotExist();

    refuse = true;
    await click(".trigger-now-btn");
    await click(".dialog-footer .btn-primary");
    assert.dom(".alert-error").includesText("Nothing to announce");
  });

  // parity: plugin-automation.editor.change-script
  // parity: plugin-automation.editor.change-trigger
  test("asks before a new script or trigger resets the fields", async function (assert) {
    await visit("/admin/plugins/automation/automation/1");
    const scripts = selectKit(".scriptables");
    const triggers = selectKit(".triggerables");

    await scripts.expand();
    await scripts.selectRowByValue("pin_topic");
    await click(".dialog-footer .btn-default");
    assert.deepEqual(saved, [], "nothing happens when declined");

    await scripts.expand();
    await scripts.selectRowByValue("pin_topic");
    await click(".dialog-footer .btn-primary");
    await triggers.expand();
    await triggers.selectRowByValue("recurring");
    await click(".dialog-footer .btn-primary");

    assert.deepEqual(
      saved.map(({ script, trigger }) => [script, trigger]),
      [
        ["pin_topic", "point_in_time"],
        ["banner_topic", "recurring"],
      ]
    );
  });

  // parity: plugin-automation.new.filter
  test("finds a script by name when adding an automation", async function (assert) {
    await visit("/admin/plugins/automation/automation/new");
    assert.dom(".admin-section-landing-item").exists({ count: 2 });

    await fillIn(".admin-section-landing__header-filter", "pin");
    assert.dom(".admin-section-landing-item").exists({ count: 1 });
  });
});

const SCRIPT = ".scriptables";
const TRIGGER = ".triggerables";

acceptance("Automation | edit | new select controls", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_new_select_controls: true });

  let automation;
  let saved;

  needs.hooks.beforeEach(() => {
    saved = [];
    automation = {
      id: 1,
      name: "Night riders",
      enabled: false,
      script: { id: "append_last_edited_by", templates: [], fields: [] },
      trigger: { id: "recurring", templates: [], fields: [] },
    };
  });

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/automation.json", () =>
      helper.response({ id: "automation", name: "automation", enabled: true })
    );
    server.get("/admin/plugins/automation/scriptables.json", () =>
      helper.response({
        scriptables: [
          { id: "append_last_edited_by", name: "Append last edited by" },
          { id: "post", name: "Create a post" },
        ],
      })
    );
    server.get("/admin/plugins/automation/triggerables.json", () =>
      helper.response({
        triggerables: [
          { id: "recurring", name: "Recurring" },
          { id: "user_promoted", name: "User promoted" },
        ],
      })
    );
    server.get("/admin/plugins/automation/automations/1.json", () =>
      helper.response({ automation })
    );
    server.put("/admin/plugins/automation/automations/1.json", (request) => {
      const data = JSON.parse(request.requestBody).automation;
      saved.push(data);
      automation = {
        ...automation,
        script: { ...automation.script, id: data.script },
        trigger: { ...automation.trigger, id: data.trigger },
      };
      return helper.response({ automation });
    });
  });

  test("a new script is only saved once confirmed", async function (assert) {
    await visit("/admin/plugins/automation/automation/1");
    assert.dSelect(SCRIPT).hasLabel("Append last edited by");

    await dSelect(SCRIPT).select("post");
    assert
      .dom(".dialog-body")
      .includesText(i18n("discourse_automation.confirm_automation_reset"));
    await click(".dialog-footer .btn-default");

    assert.dSelect(SCRIPT).hasLabel("Append last edited by");
    assert.deepEqual(saved, [], "declining changes nothing");

    await dSelect(SCRIPT).select("post");
    await click(".dialog-footer .btn-primary");

    assert.strictEqual(saved[0].script, "post");
  });

  test("a new trigger is only saved once confirmed", async function (assert) {
    await visit("/admin/plugins/automation/automation/1");
    assert.dSelect(TRIGGER).hasLabel("Recurring");

    await dSelect(TRIGGER).select("user_promoted");
    await click(".dialog-footer .btn-default");
    assert.dSelect(TRIGGER).hasLabel("Recurring");

    await dSelect(TRIGGER).select("user_promoted");
    await click(".dialog-footer .btn-primary");

    assert.strictEqual(saved[0].trigger, "user_promoted");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/automation/automation/1",
      "stays on the page to fill in the trigger's fields"
    );
  });

  test("the first trigger is saved right away", async function (assert) {
    automation.trigger.id = null;

    await visit("/admin/plugins/automation/automation/1");
    assert.dom(TRIGGER).hasText(i18n("discourse_automation.select_trigger"));
    assert
      .dom(`${TRIGGER} input[role='combobox']`)
      .doesNotExist("a script has a handful of triggers, so none are searched");

    await dSelect(TRIGGER).select("recurring");

    assert.dom(".dialog-body").doesNotExist();
    assert.strictEqual(saved[0].trigger, "recurring");
  });

  test("a trigger forced by the script can't be changed", async function (assert) {
    automation.script.forced_triggerable = { triggerable: "recurring" };

    await visit("/admin/plugins/automation/automation/1");

    assert.dSelect(TRIGGER).isDisabled();
  });
});
