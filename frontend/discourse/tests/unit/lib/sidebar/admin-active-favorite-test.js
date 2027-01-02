import { module, test } from "qunit";
import { activeFavoriteUrl } from "discourse/lib/sidebar/admin-active-favorite";

// The feature pages' routes, a tab's detail pages (a report) included.
function recognize(url) {
  const [, , , item_id, tab_id, detail] = url.split("/");
  const item = { name: "adminFeatures.item", params: { item_id } };
  const tab = {
    name: "adminFeatures.item.tab",
    params: { tab_id },
    parent: item,
  };
  if (detail) {
    return {
      name: "adminFeatures.item.tab.page",
      params: { detail },
      parent: tab,
    };
  }
  return tab_id ? tab : item;
}

const active = (url, ...favorites) =>
  activeFavoriteUrl(
    favorites.map((favorite) => ({ url: favorite, title: "A › b" })),
    { currentURL: url, currentRoute: recognize(url), recognize }
  );

module("Unit | Lib | Sidebar | admin active favorite", function () {
  test("a page under a tab", function (assert) {
    const reports = "/admin/features/reports/reports";

    assert.strictEqual(
      active(`${reports}/signups`, reports, `${reports}/signups`),
      `${reports}/signups`,
      "itself first"
    );
    assert.strictEqual(
      active(`${reports}/posts`, reports, `${reports}/signups`),
      reports,
      "else its tab, not another page under it"
    );
    assert.strictEqual(
      active(`${reports}/posts`, `${reports}/signups`),
      undefined
    );
  });

  test("the order of favorites doesn't matter", function (assert) {
    const [tab, feature, page] = [
      "/admin/features/logo/mobile",
      "/admin/features/logo",
      "/admin/features/appearance",
    ];

    assert.strictEqual(active(tab, page, feature, tab), tab);
    assert.strictEqual(active(tab, tab, feature, page), tab);
    assert.strictEqual(active(tab, page, feature), feature);
    assert.strictEqual(active(tab, page), page);
  });
});
