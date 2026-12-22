import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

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
