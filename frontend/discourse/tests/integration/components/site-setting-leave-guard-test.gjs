import { click, render, settled, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

function dirtySetting() {
  return {
    setting: "title",
    definition: { type: "string" },
    value: "old",
    pendingValue: "new",
    validationMessage: null,
    committed: false,
    rolledBack: false,
    commit() {
      this.committed = true;
    },
    rollback() {
      this.rolledBack = true;
    },
  };
}

module("Integration | Component | site setting leave guard", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(async function () {
    this.tracker = this.owner.lookup("service:site-setting-change-tracker");
    this.writes = 0;
    pretender.put("/admin/site_settings/bulk_update.json", () => {
      this.writes++;
      return response({ success: "OK" });
    });

    this.setting = dirtySetting();
    this.tracker.add(this.setting);

    await render(<template><DialogHolder /></template>);
    this.leaving = this.tracker.confirmTransition();
    await settled();
  });

  // parity: settings-save.leave-guard.choices
  test("asks before leaving with Save and Discard and no third choice", function (assert) {
    assert.dom(".dialog-body").hasText("You have 1 unsaved change");
    assert.dom(".dialog-footer .btn").exists({ count: 2 });
    assert.dom(".dialog-footer .btn-primary").hasText("Save all changes");
    assert.dom(".dialog-footer .btn-default").hasText("Discard changes");
    assert.dom(".dialog-close").doesNotExist();
  });

  // parity: settings-save.leave-guard.save
  test("Save sends the change, then lets the navigation go on", async function (assert) {
    await click(".dialog-footer .btn-primary");
    await this.leaving;

    assert.strictEqual(this.writes, 1);
    assert.true(this.setting.committed);
    assert.false(this.tracker.hasUnsavedChanges);
  });

  // parity: settings-save.leave-guard.discard
  test("Discard drops the change, then lets the navigation go on", async function (assert) {
    await click(".dialog-footer .btn-default");
    await this.leaving;

    assert.strictEqual(this.writes, 0);
    assert.true(this.setting.rolledBack);
    assert.false(this.tracker.hasUnsavedChanges);
  });

  for (const [how, dismiss] of [
    ["pressing Escape", () => triggerKeyEvent(document, "keydown", "Escape")],
    ["clicking outside", () => click(".dialog-overlay")],
  ]) {
    // parity: settings-save.leave-guard.dismiss-discards
    test(`dismissing by ${how} drops the change like Discard`, async function (assert) {
      await dismiss();
      await this.leaving;

      assert.dom(".dialog-body").doesNotExist();
      assert.strictEqual(this.writes, 0);
      assert.true(this.setting.rolledBack);
      assert.false(this.tracker.hasUnsavedChanges);
    });
  }
});
