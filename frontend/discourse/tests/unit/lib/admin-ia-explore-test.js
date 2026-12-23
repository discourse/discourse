import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { exploreList } from "discourse/admin/lib/admin-ia-explore";
import { resetAdminFeatures } from "discourse/lib/admin-ia-plugin-features";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { i18n } from "discourse-i18n";

const BADGES = {
  kind: "feature",
  setting: "enable_badges",
  reason: "new_members",
  count: 12,
};
const GIFS = {
  kind: "feature",
  setting: "enable_gifs",
  reason: "likes",
  count: 80,
};
const WIZARD = { kind: "setup_wizard" };

const addNew = (id, route = "adminReports") =>
  addAdminFeature({
    section: "analytics",
    item: { id, name: id, isNew: true },
    tabs: [{ id: "one", route }],
  });

module("Unit | Lib | admin IA explore", function (hooks) {
  setupTest(hooks);
  hooks.afterEach(() => resetAdminFeatures());

  const list = (context, data, visits = []) =>
    exploreList(data, {
      user: { admin: true, staff: true },
      visits: visits.map((url) => ({ url, title: url, at: Date.now() })),
      router: getOwner(context).lookup("service:router"),
    });
  const ids = (...args) => list(...args).map(({ id }) => id);

  test("has the setup first, then useful and new features in turn", function (assert) {
    addNew("insights");
    addNew("polls-plus");
    addNew("rooms");

    assert.deepEqual(ids(this, { suggestions: [BADGES, GIFS, WIZARD] }), [
      "setup_wizard",
      "badges",
      "insights",
      "emoji-and-reactions/gifs",
      "polls-plus",
      "rooms",
    ]);
  });

  test("says why this site could use a feature", function (assert) {
    const [page] = list(this, { suggestions: [BADGES] });

    assert.strictEqual(page.url, "/admin/features/badges/badges");
    assert.strictEqual(
      page.description,
      i18n("admin.new_navigation.explore.feature.new_members", { count: 12 })
    );
  });

  test("leaves out what was rotated out", function (assert) {
    addNew("insights");

    assert.deepEqual(
      ids(this, {
        suggestions: [WIZARD, BADGES],
        rotated_out: ["setup_wizard", "insights"],
      }),
      ["badges"]
    );
  });

  test("leaves out what's in Home's Recent, until it drops out of it", function (assert) {
    addNew("insights", "adminReports");
    addNew("rooms", "adminEmojis");
    const data = { suggestions: [BADGES, GIFS] };

    assert.deepEqual(
      ids(this, data, [
        "/admin/reports",
        "/admin/features/rooms",
        "/admin/features/badges/badges",
        "/admin/features/emoji-and-reactions/emoji",
      ]),
      ["emoji-and-reactions/gifs"],
      "by any of a feature's pages, but only by a tab's own"
    );

    const others = ["a", "b", "c", "d", "e", "f"].flatMap((page) => [
      `/admin/${page}`,
      `/admin/${page}`,
    ]);
    assert.true(
      ids(this, data, ["/admin/reports", ...others]).includes("insights")
    );
  });

  test("skips settings the registry doesn't place, and unknown kinds", function (assert) {
    assert.deepEqual(
      ids(this, {
        suggestions: [
          { kind: "something_new" },
          { kind: "feature", setting: "not_a_feature", reason: "likes" },
        ],
      }),
      []
    );
  });
});
