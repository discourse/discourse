import { module, test } from "qunit";
import {
  featureSearchIndex,
  homeActions,
} from "discourse/admin/lib/admin-ia-actions";
import PreloadStore from "discourse/lib/preload-store";
import {
  addAdminFeature,
  chatFeature,
  setupPluginFeatures,
} from "discourse/tests/helpers/admin-ia-helpers";

const site = { chat_enabled: true, enable_gifs: false };
const isOn = (setting) => site[setting];
const labels = (actions) =>
  actions.map((a) => (a.type === "toggle" ? `${a.on} ${a.name}` : a.term));

module("Unit | Lib | admin IA actions", function (hooks) {
  setupPluginFeatures(hooks);

  test("offers the opposite of a feature's current state", function (assert) {
    assert.deepEqual(labels(homeActions("chat", isOn)), ["false Chat", "chat"]);
    assert.deepEqual(
      labels(homeActions("gif", isOn)),
      ["gif"],
      "a part of a feature is a setting on its tab"
    );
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
      "Advanced › Email settings",
      "Advanced › Email settings › Server",
    ]);
    assert.deepEqual(found("sendgrid"), found("smtp"));
    assert.deepEqual(found("changelog"), [
      "Site details › Updates",
      "Site details › Updates › What's new",
    ]);
  });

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

  test("lists the sidebar's pages, and names features by the page they're on", function (assert) {
    const index = featureSearchIndex({ admin: true }, router);
    const byId = (id) => index.pages.find((page) => page.id === id);

    assert.strictEqual(
      byId("admin:feature:page/members").url,
      "/admin/features/members"
    );
    assert.strictEqual(
      byId("admin:feature:page/members").label,
      "Member experience"
    );
    assert.strictEqual(
      byId("admin:feature:engagement/search").label,
      "Member experience › Search"
    );
    assert.true(
      found("Engagement").includes("Member experience"),
      "a page is found by its parts' headings"
    );
  });

  test("a feature opens its first tab, also when that's a plugin's own page", function (assert) {
    const feature = chatFeature();
    addAdminFeature({
      ...feature,
      item: { ...feature.item, id: "boards", name: "Boards" },
      tabs: [
        { id: "boards", name: "Boards", route: "adminPlugins.show.boards" },
        ...feature.tabs,
      ],
    });
    const { pages } = featureSearchIndex({ admin: true }, router);
    const urlOf = (id) =>
      pages.find((page) => page.id === `admin:feature:community/${id}`)?.url;

    assert.strictEqual(urlOf("boards/boards"), "/admin/elsewhere");
    assert.strictEqual(urlOf("boards"), "/admin/elsewhere");
  });

  test("names the pages outside the features as their headers do", function (assert) {
    const labelOf = (id, user = { admin: true }) =>
      featureSearchIndex(user, router).pages.find(
        (page) => page.id === `admin:feature:${id}`
      )?.label;

    assert.strictEqual(labelOf("history"), "Recent activity");
    assert.strictEqual(
      labelOf("recent_changes"),
      "Recent activity › Recent changes"
    );
    assert.true(found("History").includes("Recent activity"));
    assert.strictEqual(
      labelOf("recent_changes", { moderator: true }),
      undefined,
      "moderators don't see the setting changes"
    );
  });

  test("moderators get features only, by their section", function (assert) {
    const pages = featureSearchIndex({ moderator: true }, router).pages;

    assert.false(pages.some((page) => page.id.includes(":page/")));
  });
});
