import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import { pageForRoute } from "discourse/admin/lib/admin-ia-page";

const route = (name, params = {}, parent = null, attributes) => ({
  name,
  params,
  parent,
  attributes,
});
const item = route("adminFeatures.item", {
  section_id: "appearance",
  item_id: "branding",
});

module("Unit | Lib | admin IA page", function (hooks) {
  setupTest(hooks);

  test("names pages for history", function (assert) {
    assert.deepEqual(
      pageForRoute(route("adminFeatures.item.tab", { tab_id: "fonts" }, item)),
      { title: "Branding › Fonts", icon: "palette" }
    );
    assert.deepEqual(
      pageForRoute(
        route("adminFeatures.section", { section_id: "appearance" })
      ),
      { title: "Appearance", icon: "paintbrush" }
    );
    assert.strictEqual(
      pageForRoute(route("adminBadges"))?.title,
      "Badges",
      "a tab named like its feature isn't repeated"
    );
    assert.strictEqual(
      pageForRoute(route("adminEmojis.settings"))?.title,
      "Emoji & reactions › Emoji",
      "today's pages, by the tab that covers them"
    );
    assert.strictEqual(
      pageForRoute(route("adminRecentChanges"))?.title,
      "Recent changes"
    );
    assert.strictEqual(pageForRoute(route("discovery.latest")), undefined);
  });

  test("names a page under a tab after its model", function (assert) {
    assert.strictEqual(
      pageForRoute(
        route("adminBadges.show", { badge_id: 1 }, route("adminBadges"), {
          name: "Welcome",
        })
      )?.title,
      "Badges › Welcome"
    );
  });
});
