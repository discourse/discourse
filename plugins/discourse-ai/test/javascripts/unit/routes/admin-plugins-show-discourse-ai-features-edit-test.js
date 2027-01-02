import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

const MODULES = [
  { id: 1, module_name: "summarization" },
  { id: 8, module_name: "spam" },
  { id: 11, module_name: "automation_triage" },
];

module(
  "Unit | Route | admin-plugins/show/discourse-ai-features/edit",
  function (hooks) {
    setupTest(hooks);

    hooks.beforeEach(function () {
      this.route = this.owner.lookup(
        "route:admin-plugins/show/discourse-ai-features/edit"
      );
      sinon.stub(this.route, "modelFor").returns(MODULES);
      this.replaceWith = sinon.stub(this.route.router, "replaceWith");
      this.redirect = (model, id) =>
        this.route.redirect(model, { to: { params: { id } } });
    });

    test("a numeric id goes to the module's name", async function (assert) {
      const model = await this.route.model({ id: "1" });
      this.redirect(model, "1");

      assert.deepEqual(this.replaceWith.args, [
        ["adminPlugins.show.discourse-ai-features.edit", "summarization"],
      ]);
    });

    test("an automation module lists its automations", async function (assert) {
      const model = await this.route.model({ id: "automation_triage" });
      this.redirect(model, "automation_triage");

      assert.strictEqual(model, MODULES[2]);
      assert.true(this.replaceWith.notCalled, "stays on the module's page");
    });

    test("a missing automation module still has a page", async function (assert) {
      const model = await this.route.model({ id: "automation_reports" });
      this.redirect(model, "automation_reports");

      assert.deepEqual(model, {
        module_name: "automation_reports",
        unavailable: true,
      });
      assert.true(this.replaceWith.notCalled, "stays on the module's page");
    });

    test("an unknown module goes to the features list", async function (assert) {
      const model = await this.route.model({ id: "nope" });
      this.redirect(model, "nope");

      assert.deepEqual(this.replaceWith.args, [
        ["adminPlugins.show.discourse-ai-features"],
      ]);
    });

    test("a module with its own page goes there", async function (assert) {
      const model = await this.route.model({ id: "spam" });
      this.redirect(model, "spam");

      assert.deepEqual(this.replaceWith.args, [
        ["adminPlugins.show.discourse-ai-spam"],
      ]);
    });
  }
);
