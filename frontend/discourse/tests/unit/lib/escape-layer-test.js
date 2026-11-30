import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import EscapeLayer from "discourse/lib/-internals/escape-layer";

module("Unit | Lib | escape-layer", function (hooks) {
  setupTest(hooks);

  test("a layer that closes while a key is handled leaves that key to no one else", function (assert) {
    const lower = new EscapeLayer({});
    const upper = new EscapeLayer({});
    const event = new KeyboardEvent("keydown", { key: "Escape" });

    assert.true(upper.isTop(event), "the newest layer takes the key");

    // A real key press runs microtasks between listeners, so the top layer can close and
    // unmount before a lower layer's listener checks the same event.
    upper.destroy();

    assert.false(lower.isTop(event), "the layer below does not take it too");
    assert.true(
      lower.isTop(new KeyboardEvent("keydown", { key: "Escape" })),
      "the next key reaches the layer below"
    );
  });
});
