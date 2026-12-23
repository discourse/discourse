import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  pageForRoute,
  resetReportTitles,
} from "discourse/admin/lib/admin-ia-page";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

const route = (name, params = {}, parent = null, attributes) => ({
  name,
  params,
  parent,
  attributes,
});
const item = route("adminFeatures.item", { item_id: "logo" });

module("Unit | Lib | admin IA page", function (hooks) {
  setupTest(hooks);
  hooks.beforeEach(() => resetReportTitles());

  test("names pages for history and favorites", async function (assert) {
    assert.deepEqual(
      await pageForRoute(
        route("adminFeatures.item.tab", { tab_id: "mobile" }, item)
      ),
      { title: "Logo › Mobile", icon: "image" }
    );
    assert.strictEqual(
      (
        await pageForRoute(
          route("adminFeatures.item.tab", { tab_id: "logo" }, item)
        )
      )?.title,
      "Logo",
      "a tab named like its feature isn't repeated"
    );
    assert.deepEqual(
      await pageForRoute(
        route("adminFeatures.item", { item_id: "appearance" })
      ),
      { title: "Appearance", icon: "paintbrush" }
    );
    assert.strictEqual(
      (await pageForRoute(route("adminEmojis.settings")))?.title,
      "Emoji & reactions › Emoji",
      "today's pages, by the tab that covers them"
    );
    assert.strictEqual(
      (await pageForRoute(route("admin.backups.logs")))?.title,
      "Backups › Logs",
      "a tab's own page"
    );
    assert.strictEqual(
      await pageForRoute(route("discovery.latest")),
      undefined
    );
  });

  test("names a page under a tab after what it shows", async function (assert) {
    pretender.get("/admin/reports", () =>
      response({ reports: [{ type: "signups", title: "Signups" }] })
    );
    assert.strictEqual(
      (await pageForRoute(route("adminReport", { type: "signups" })))?.title,
      "Reports › Signups",
      "a report"
    );
    assert.strictEqual(
      (await pageForRoute(route("adminReport", { type: "gone" })))?.title,
      "Reports",
      "a report the list doesn't know"
    );
    assert.strictEqual(
      (
        await pageForRoute(
          route("adminBadge", { badge_id: 1 }, null, {
            name: "Welcome",
          })
        )
      )?.title,
      "Badges › Welcome",
      "a page named by its model"
    );
  });
});
