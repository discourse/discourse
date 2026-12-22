import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHeatPresets, {
  presetFor,
  PRESETS,
  THRESHOLDS,
} from "discourse/admin/components/admin-heat-presets";
import SiteSetting from "discourse/admin/models/site-setting";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";

const values = (automatic, thresholds) => ({
  automatic_topic_heat_values: automatic,
  ...Object.fromEntries(THRESHOLDS.map((name, i) => [name, thresholds[i]])),
});

module("Integration | Component | AdminHeatPresets", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.store = this.owner.lookup("service:admin-site-setting-store");
    this.tracker = this.owner.lookup("service:site-setting-change-tracker");
    this.store.register(
      Object.entries(values("false", PRESETS.average)).map(([setting, value]) =>
        SiteSetting.create({ setting, value: String(value), type: "string" })
      )
    );
  });

  test("presetFor", function (assert) {
    assert.strictEqual(presetFor(values(true, PRESETS.busy)), "automatic");
    assert.strictEqual(presetFor(values(false, PRESETS.quiet)), "quiet");
    assert.strictEqual(presetFor(values(false, [1, 2, 3, 4, 5, 6])), "custom");
  });

  test("a preset drafts the thresholds for the Save bar", async function (assert) {
    await render(<template><AdminHeatPresets /></template>);
    assert.form().field("preset").hasValue("average");
    assert
      .dom("select")
      .hasAttribute("aria-labelledby", "admin-heat-presets-title");

    await formKit().field("preset").select("busy");

    assert.strictEqual(
      this.store.get("topic_views_heat_high").buffered.get("value"),
      "10000"
    );
    assert.strictEqual(this.tracker.count, 6, "automatic stays off");
  });

  test("Automatic drafts only its switch", async function (assert) {
    await render(<template><AdminHeatPresets /></template>);
    await formKit().field("preset").select("automatic");

    assert.strictEqual(this.tracker.count, 1);
    assert.strictEqual(
      this.store.get("automatic_topic_heat_values").buffered.get("value"),
      "true"
    );
  });

  test("Custom leaves the thresholds to edit in the list", async function (assert) {
    await render(<template><AdminHeatPresets /></template>);
    await formKit().field("preset").select("custom");

    assert.form().field("preset").hasValue("custom");
    assert.strictEqual(this.tracker.count, 0);
  });
});
