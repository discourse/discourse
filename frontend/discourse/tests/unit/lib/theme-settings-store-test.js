import { module, test } from "qunit";
import {
  clearSettings,
  getObjectForTheme,
  getSetting,
  registerSettings,
} from "discourse/lib/theme-settings-store";

module("Unit | Lib | theme-settings-store", function (hooks) {
  hooks.afterEach(function () {
    clearSettings();
  });

  test("updates existing theme settings object in place after clearSettings", function (assert) {
    registerSettings(42, { title: "first", removed: true });
    const ref = getObjectForTheme(42);
    assert.strictEqual(ref.title, "first");
    assert.true(ref.removed);

    clearSettings();
    registerSettings(42, { title: "second", added: 123 });

    assert.strictEqual(getObjectForTheme(42), ref);
    assert.strictEqual(ref.title, "second");
    assert.strictEqual(ref.added, 123);
    assert.false(Object.hasOwn(ref, "removed"));
  });

  test("handles Object.prototype property names as own settings", function (assert) {
    registerSettings(99, { toString: "custom-string", constructor: "custom" });

    assert.strictEqual(getSetting(99, "toString"), "custom-string");
    assert.strictEqual(getSetting(99, "constructor"), "custom");

    clearSettings();
    registerSettings(99, { other: "value" });

    assert.false(Object.hasOwn(getObjectForTheme(99), "toString"));
    assert.strictEqual(getSetting(99, "other"), "value");
  });
});
