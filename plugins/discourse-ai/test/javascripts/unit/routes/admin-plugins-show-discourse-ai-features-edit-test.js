import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Unit | Route | admin-plugins/show/discourse-ai-features/edit",
  function (hooks) {
    setupTest(hooks);

    hooks.beforeEach(function () {
      this.route = this.owner.lookup(
        "route:admin-plugins/show/discourse-ai-features/edit"
      );
      sinon.stub(this.route, "modelFor").returns([
        { id: 1, module_name: "summarization" },
        { id: 13, module_name: "image_caption" },
      ]);
      pretender.get("/admin/config/site_settings.json", (request) =>
        response({
          site_settings: [
            {
              setting: `${request.queryParams.filter_area}_enabled`,
              value: "true",
              type: "bool",
            },
          ],
        })
      );
    });

    test("finds a module by its name", async function (assert) {
      const model = await this.route.model({ id: "image_caption" });

      assert.strictEqual(model.module_name, "image_caption");
      assert.deepEqual(
        model.formData,
        { "ai-features/image_caption_enabled": true },
        "loads that module's settings"
      );
    });

    test("finds a module by its numeric id", async function (assert) {
      const model = await this.route.model({ id: "13" });

      assert.strictEqual(model.module_name, "image_caption");
      assert.deepEqual(model.formData, {
        "ai-features/image_caption_enabled": true,
      });
    });

    test("finds nothing for an unknown module", async function (assert) {
      assert.strictEqual(await this.route.model({ id: "nope" }), undefined);
      assert.strictEqual(await this.route.model({ id: "99" }), undefined);
    });
  }
);
