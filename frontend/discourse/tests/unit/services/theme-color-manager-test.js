import { run } from "@ember/runloop";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

module("Unit | Service | theme-color-manager", function (hooks) {
  setupTest(hooks);

  let clock;
  let manager;
  let meta;

  hooks.beforeEach(function () {
    clock = sinon.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    manager = this.owner.lookup("service:theme-color-manager");
    meta = document.createElement("meta");
    meta.name = "theme-color";
    meta.content = "#fff";
    document.head.prepend(meta);
  });

  hooks.afterEach(function () {
    meta.remove();
    sinon.restore();
  });

  function dim(id, color = "rgb(0, 0, 0)") {
    manager.getAndStoreUnderlyingThemeColorAsRGBArray();
    return manager.updateThemeColorDimmingOverlay({
      dimmingOverlayId: id,
      color,
      alpha: 0.5,
      abortRemoval: true,
    });
  }

  test("backdrops follow the active color scheme between presentations", function (assert) {
    const dark = meta.cloneNode();
    dark.content = "#333";
    dark.media = "all";
    meta.media = "none";
    meta.after(dark);
    try {
      dim("sheet");
      assert.strictEqual(
        meta.content,
        "#fff",
        "the inactive color is untouched"
      );
      assert.strictEqual(dark.content, "rgb(26,26,26)", "the dark color dims");

      manager.removeThemeColorDimmingOverlay("sheet");
      clock.tick(20);
      assert.strictEqual(dark.content, "#333", "the dark color returns");

      dark.media = "none";
      meta.media = "all";
      dim("sheet");
      assert.strictEqual(
        meta.content,
        "rgb(128,128,128)",
        "the light color now dims"
      );
    } finally {
      dark.remove();
    }
  });

  test("percentage and space-separated RGB colors dim like their numeric equivalents", function (assert) {
    meta.content = "rgb(100%, 0%, 0%)";
    dim("sheet", "rgb(0 0 255 / 100%)");
    assert.strictEqual(meta.content, "rgb(128,0,128)");

    manager.removeThemeColorDimmingOverlay("sheet");
    clock.tick(20);
    assert.strictEqual(meta.content, "rgb(100%, 0%, 0%)");
  });

  test("the backdrop color and travel opacity both affect dimming", function (assert) {
    const overlay = dim("sheet", "rgba(0, 0, 0, 0.5)");
    assert.strictEqual(
      meta.content,
      "rgb(191,191,191)",
      "a half-opacity backdrop with a half-transparent color dims by a quarter"
    );

    manager.updateThemeColorDimmingOverlayAlphaValue(overlay, 1);
    assert.strictEqual(
      meta.content,
      "rgb(128,128,128)",
      "the background color stays translucent at full travel"
    );

    dim("sheet", "rgba(0, 0, 0, 0)");
    assert.strictEqual(
      meta.content,
      "rgb(255,255,255)",
      "a transparent background leaves the page color unchanged"
    );
  });

  test("spring overshoot respects the opacity limits of a translucent backdrop", function (assert) {
    const overlay = dim("sheet", "rgba(0, 0, 0, 0.5)");

    manager.updateThemeColorDimmingOverlayAlphaValue(overlay, 1.2);
    assert.strictEqual(
      meta.content,
      "rgb(128,128,128)",
      "overshoot cannot darken the page beyond the background alpha"
    );

    manager.updateThemeColorDimmingOverlayAlphaValue(overlay, -0.2);
    assert.strictEqual(
      meta.content,
      "rgb(255,255,255)",
      "negative opacity leaves the page color unchanged"
    );
  });

  test("the last backdrop restores the page color including its alpha", function (assert) {
    meta.content = "rgba(80, 120, 160, 0.5)";
    dim("sheet");
    assert.strictEqual(meta.content, "rgb(40,60,80)");

    manager.removeThemeColorDimmingOverlay("sheet");
    clock.tick(20);
    assert.strictEqual(meta.content, "rgba(80, 120, 160, 0.5)");
  });

  test("a temporary theme color lasts only as long as the backdrops", function (assert) {
    const selector = 'meta[name="theme-color"]';
    const tags = document.querySelectorAll(selector);
    for (const tag of tags) {
      sinon.stub(tag, "media").get(() => "not all");
    }

    dim("sheet");
    assert.strictEqual(
      document.querySelectorAll(selector).length,
      tags.length + 1
    );
    manager.removeThemeColorDimmingOverlay("sheet");
    clock.tick(20);
    assert.deepEqual(
      [...document.querySelectorAll(selector)],
      [...tags],
      "the page can choose its own color again"
    );
  });

  test("stacked backdrops dim the theme color in presentation order", function (assert) {
    const bottom = dim("bottom");
    dim("top", "rgba(255, 0, 0, 1)");
    assert.strictEqual(meta.content, "rgb(191,64,64)");

    manager.updateThemeColorDimmingOverlayAlphaValue(bottom, 1);
    assert.strictEqual(meta.content, "rgb(128,0,0)");

    manager.removeThemeColorDimmingOverlay("top");
    clock.tick(20);
    assert.strictEqual(
      meta.content,
      "rgb(0,0,0)",
      "the lower backdrop remains"
    );

    manager.removeThemeColorDimmingOverlay("bottom");
    clock.tick(20);
    assert.strictEqual(meta.content, "#fff", "the page color returns");
  });

  test("an unsupported backdrop color leaves the other overlays intact", function (assert) {
    dim("bottom");
    dim("top", "color(display-p3 1 0 0)");
    assert.strictEqual(meta.content, "rgb(128,128,128)");
  });

  test("replacing a backdrop restarts the delay before removing its dimming", function (assert) {
    dim("sheet");
    manager.removeThemeColorDimmingOverlay("sheet");
    clock.tick(10);

    dim("sheet");
    manager.removeThemeColorDimmingOverlay("sheet");
    clock.tick(10);
    assert.strictEqual(
      meta.content,
      "rgb(128,128,128)",
      "the first removal was cancelled"
    );

    clock.tick(10);
    assert.strictEqual(meta.content, "#fff", "only the latest removal runs");
  });

  test("destroying the service releases the theme color and any pending removal", function (assert) {
    dim("sheet");
    manager.updateUnderlyingThemeColor("#abcdef");
    manager.removeThemeColorDimmingOverlay("sheet");
    run(() => manager.destroy());

    assert.strictEqual(
      meta.content,
      "#abcdef",
      "the latest page color returns"
    );
    meta.content = "#123456";
    clock.tick(20);
    assert.strictEqual(
      meta.content,
      "#123456",
      "a pending timer cannot overwrite the next page"
    );
  });
});
