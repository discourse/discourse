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

  test("only modal layers count for the top modal", function (assert) {
    const lower = new EscapeLayer({}, undefined, { modal: true });
    const upper = new EscapeLayer({}, undefined, { modal: true });
    const popup = new EscapeLayer({});
    const event = new KeyboardEvent("keydown", { key: "Enter" });

    assert.true(
      upper.isTopModal(event),
      "the newest modal takes the key past a popup above it"
    );
    assert.true(
      popup.isTop(new KeyboardEvent("keydown", { key: "Escape" })),
      "the popup is still the top layer"
    );

    upper.destroy();

    assert.false(
      lower.isTopModal(event),
      "a modal that closes while a key is handled leaves that key to no one else"
    );
    assert.true(
      lower.isTopModal(new KeyboardEvent("keydown", { key: "Enter" })),
      "the next key reaches the modal below"
    );
  });
});
