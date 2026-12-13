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
    assert.strictEqual(
      meta.content,
      "rgb(255,255,255)",
      "the page color returns"
    );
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
    assert.strictEqual(
      meta.content,
      "rgb(255,255,255)",
      "only the latest removal runs"
    );
  });

  test("destroying the service releases the theme color and any pending removal", function (assert) {
    dim("sheet");
    manager.updateUnderlyingThemeColor("#abcdef");
    manager.removeThemeColorDimmingOverlay("sheet");
    run(() => manager.destroy());

    assert.strictEqual(
      meta.content,
      "rgb(171,205,239)",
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
