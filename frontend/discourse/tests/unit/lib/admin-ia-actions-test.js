import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { homeActions } from "discourse/admin/lib/admin-ia-actions";

const site = { enable_gifs: false, enable_emoji: true };
const isOn = (setting) => site[setting];
const labels = (actions) =>
  actions.map((a) => (a.type === "toggle" ? `${a.on} ${a.name}` : a.term));

module("Unit | Lib | admin IA actions", function (hooks) {
  setupTest(hooks);

  test("offers the opposite of a feature's current state", function (assert) {
    assert.deepEqual(labels(homeActions("gifs", isOn)), [
      "true Emoji & reactions › GIFs",
      "gifs",
    ]);
  });

  test("a verb only offers that direction", function (assert) {
    assert.deepEqual(labels(homeActions("turn off gifs", isOn)), [
      "turn off gifs",
    ]);
    assert.deepEqual(labels(homeActions("enable gifs", isOn)), [
      "true Emoji & reactions › GIFs",
      "enable gifs",
    ]);
  });

  test("skips features the site doesn't have, and empty queries", function (assert) {
    assert.deepEqual(labels(homeActions("badges", isOn)), ["badges"]);
    assert.deepEqual(homeActions("  ", isOn), []);
  });
});
