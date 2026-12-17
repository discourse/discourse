import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHeatPresets, {
  presetFor,
  PRESETS,
  THRESHOLDS,
} from "discourse/admin/components/admin-heat-presets";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";

const values = (automatic, thresholds) => ({
  automatic_topic_heat_values: automatic,
  ...Object.fromEntries(THRESHOLDS.map((name, i) => [name, thresholds[i]])),
});

module("Integration | Component | AdminHeatPresets", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: Object.entries(values(false, PRESETS.average)).map(
          ([setting, value]) => ({ setting, value })
        ),
      })
    );
  });

  test("presetFor", function (assert) {
    assert.strictEqual(presetFor(values(true, PRESETS.busy)), "automatic");
    assert.strictEqual(presetFor(values(false, PRESETS.quiet)), "quiet");
    assert.strictEqual(presetFor(values(false, [1, 2, 3, 4, 5, 6])), "custom");
  });

  test("choosing a preset saves the real thresholds", async function (assert) {
    pretender.put("/admin/site_settings/bulk_update.json", (request) => {
      const { settings } = parsePostData(request.requestBody);
      assert.step(
        [
          settings["automatic_topic_heat_values.value"],
          settings["topic_views_heat_high.value"],
        ].join(" ")
      );
      return response({});
    });

    await render(<template><AdminHeatPresets /></template>);
    assert.form().field("preset").hasValue("average");

    await formKit().field("preset").select("busy");

    assert.verifySteps(["false 10000"]);
  });

  test("Custom leaves the thresholds alone, and links to them", async function (assert) {
    pretender.put("/admin/site_settings/bulk_update.json", () => {
      assert.step("saved");
      return response({});
    });

    await render(<template><AdminHeatPresets /></template>);
    await formKit().field("preset").select("custom");

    assert.verifySteps([]);
    assert
      .dom(".admin-heat-presets__custom")
      .hasAttribute("href", "/admin/all-settings?filter=heat");
  });

  test("shows the error when saving fails", async function (assert) {
    pretender.put("/admin/site_settings/bulk_update.json", () =>
      response(422, { errors: ["nope"] })
    );

    await render(
      <template>
        <DialogHolder />
        <AdminHeatPresets />
      </template>
    );
    await formKit().field("preset").select("quiet");

    assert.dom(".dialog-body").includesText("nope");
  });
});
