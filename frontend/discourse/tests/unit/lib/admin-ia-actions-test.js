import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  featureSearchIndex,
  homeActions,
} from "discourse/admin/lib/admin-ia-actions";
import PreloadStore from "discourse/lib/preload-store";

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

module("Unit | Lib | admin IA search index", function (hooks) {
  setupTest(hooks);

  const router = { urlFor: () => "/admin/elsewhere" };

  test("names a setting by where it lives", function (assert) {
    PreloadStore.store("adminTabSettings", {
      "localization/languages": { common: ["allowed_user_locales"] },
    });

    assert.strictEqual(
      featureSearchIndex({ admin: true }, router).settingTitles.get(
        "allowed_user_locales"
      ),
      "Localization › Languages"
    );
  });
});
