import { module, test } from "qunit";
import {
  featureSearchIndex,
  homeActions,
} from "discourse/admin/lib/admin-ia-actions";
import { setupPluginFeatures } from "discourse/tests/helpers/admin-ia-helpers";

const site = { chat_enabled: true, enable_gifs: false };
const isOn = (setting) => site[setting];
const labels = (actions) =>
  actions.map((a) => (a.type === "toggle" ? `${a.on} ${a.name}` : a.term));

module("Unit | Lib | admin IA actions", function (hooks) {
  setupPluginFeatures(hooks);

  test("offers the opposite of a feature's current state", function (assert) {
    assert.deepEqual(labels(homeActions("chat", isOn)), ["false Chat", "chat"]);
    assert.deepEqual(labels(homeActions("gif", isOn)), [
      "true Emoji & reactions › GIFs",
      "gif",
    ]);
  });

  test("a verb only offers that direction", function (assert) {
    assert.deepEqual(labels(homeActions("turn on chat", isOn)), [
      "turn on chat",
    ]);
    assert.deepEqual(labels(homeActions("disable chat", isOn)), [
      "false Chat",
      "disable chat",
    ]);
  });

  test("skips features the site doesn't have, and empty queries", function (assert) {
    assert.deepEqual(labels(homeActions("solved", isOn)), ["solved"]);
    assert.deepEqual(homeActions("  ", isOn), []);
  });
});

module("Unit | Lib | admin IA search index", function (hooks) {
  setupPluginFeatures(hooks);

  const router = { urlFor: () => "/admin/elsewhere" };
  const found = (word) =>
    featureSearchIndex({ admin: true }, router)
      .pages.filter((page) => page.keywords.includes(word))
      .map((page) => page.label);

  test("finds a tab, and its feature, by main's admin search keywords", function (assert) {
    assert.deepEqual(found("smtp"), [
      "Site details › Email settings",
      "Site details › Email settings › Server",
    ]);
    assert.deepEqual(found("sendgrid"), found("smtp"));
    assert.deepEqual(found("changelog"), [
      "Site details › Updates",
      "Site details › Updates › What's new",
    ]);
  });
});
