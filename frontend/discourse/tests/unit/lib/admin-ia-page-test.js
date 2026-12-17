import { module, test } from "qunit";
import { pageForRoute } from "discourse/admin/lib/admin-ia-page";

const route = (name, params = {}, parent = null) => ({ name, params, parent });
const item = route("adminFeatures.item", {
  section_id: "appearance",
  item_id: "branding",
});

module("Unit | Lib | admin IA page", function () {
  test("names pages for history and favorites", function (assert) {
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
      pageForRoute(route("adminEmojis.settings"))?.title,
      "Emoji & reactions › Emoji",
      "today's pages, by the tab that covers them"
    );
    assert.strictEqual(pageForRoute(route("discovery.latest")), undefined);
  });
});
