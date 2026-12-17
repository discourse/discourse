import { module, test } from "qunit";
import {
  activeSectionId,
  newNavigationSections,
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
      activeSectionId(route("admin.dashboard")),
      undefined,
      "Home"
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

  test("moderators get the same navigation, trimmed to what they can use", function (assert) {
    const router = { currentRoute: null };
    const [pinned, features] = newNavigationSections({
      router,
      moderator: true,
    });

    assert.deepEqual(
      pinned.links.map((l) => [l.name, l.route]),
      [
        ["admin_ia_dashboard", "admin.dashboard"],
        ["admin_review", "review"],
        ["admin_ia_logs", "adminLogs.staffActionLogs"],
        ["admin_ia_reports", "adminReports.index"],
      ]
    );
    assert.deepEqual(
      features.links.map((l) => l.name),
      [
        "admin_ia_all_features",
        "admin_ia_section_your-site",
        "admin_ia_section_people",
        "admin_ia_section_login-and-security",
        "admin_ia_section_moderation",
        "admin_ia_section_analytics",
      ]
    );
  });
});
