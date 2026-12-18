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
const item = route("adminFeatures.item", {
  section_id: "appearance",
  item_id: "branding",
});

module("Unit | Lib | admin IA page", function (hooks) {
  setupTest(hooks);
  hooks.beforeEach(() => resetReportTitles());

  test("names pages for history and favorites", async function (assert) {
    assert.deepEqual(
      await pageForRoute(
        route("adminFeatures.item.tab", { tab_id: "fonts" }, item)
      ),
      { title: "Branding › Fonts", icon: "palette" }
    );
    assert.deepEqual(
      await pageForRoute(
        route("adminFeatures.section", { section_id: "appearance" })
      ),
      { title: "Appearance", icon: "paintbrush" }
    );
    assert.strictEqual(
      (await pageForRoute(route("adminEmojis.settings")))?.title,
      "Emoji & reactions › Emoji",
      "today's pages, by the tab that covers them"
    );
    assert.strictEqual(
      (
        await pageForRoute(
          route("adminReports.index", {}, route("adminReports"))
        )
      )?.title,
      "Reports › Reports",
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
    const reports = route("adminReports");

    assert.strictEqual(
      (
        await pageForRoute(
          route("adminReports.show", { type: "signups" }, reports)
        )
      )?.title,
      "Reports › Signups",
      "a report"
    );
    assert.strictEqual(
      (
        await pageForRoute(
          route("adminReports.show", { type: "gone" }, reports)
        )
      )?.title,
      "Reports",
      "a report the list doesn't know"
    );
    assert.strictEqual(
      (
        await pageForRoute(
          route("adminBadges.show", { badge_id: 1 }, route("adminBadges"), {
            name: "Welcome",
          })
        )
      )?.title,
      "Badges › Welcome",
      "a page named by its model"
    );
  });
});
