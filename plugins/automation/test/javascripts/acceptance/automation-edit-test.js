import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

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

    assert.dSelect(SCRIPT).hasLabel("Create a post");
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

    assert.dSelect(TRIGGER).hasLabel("User promoted");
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
