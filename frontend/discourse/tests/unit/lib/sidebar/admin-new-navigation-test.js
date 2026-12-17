import { module, test } from "qunit";
import {
  activeSectionId,
  DEFAULT_PINNED,
  pinnedLinks,
  unplacedPluginLinks,
} from "discourse/lib/sidebar/admin-new-navigation";

const route = (name, params = {}, parent = null) => ({ name, params, parent });

module("Unit | Lib | Sidebar | admin new navigation", function () {
  test("activeSectionId", function (assert) {
    const item = route("adminFeatures.item", {
      section_id: "appearance",
      item_id: "branding",
    });

    assert.strictEqual(
      activeSectionId(
        route("adminFeatures.item.tab", { tab_id: "logo" }, item)
      ),
      "appearance",
      "a feature page"
    );
    assert.strictEqual(
      activeSectionId(route("adminEmojis.settings")),
      "writing",
      "a page the section covers"
    );
    assert.strictEqual(
      activeSectionId(
        route(
          "adminEmail.serverSettings.index",
          {},
          route("adminEmail.serverSettings")
        )
      ),
      "your-site",
      "a child of a covered page"
    );
    assert.strictEqual(
      activeSectionId(route("discovery.latest")),
      undefined,
      "anything else"
    );
  });

  test("unplacedPluginLinks keeps plugin pages the IA doesn't place", function (assert) {
    const links = [
      { name: "chat", routeModels: ["chat"] },
      { name: "custom", routeModels: ["my-custom-plugin"] },
    ];

    assert.deepEqual(
      unplacedPluginLinks(links).map((l) => l.name),
      ["custom"]
    );
  });

  test("pinnedLinks keeps the menu order and drops unknown names", function (assert) {
    assert.deepEqual(
      pinnedLinks().map((l) => l.name),
      DEFAULT_PINNED
    );
    assert.deepEqual(
      pinnedLinks(["admin_ia_backups", "gone", "admin_ia_home"]).map(
        (l) => l.name
      ),
      ["admin_ia_home", "admin_ia_backups"]
    );
  });
});
