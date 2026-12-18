import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import discoveryFixtures from "discourse/tests/fixtures/discovery-fixtures";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

/**
 * Picks the first result for `query` with the keys a keyboard user presses: Enter on the trigger,
 * the query, Down, Enter.
 *
 * @param {object} filter - The breadcrumb filter's DSelect driver.
 * @param {string} query - The text to search for.
 */
async function pickWithKeyboard(filter, query) {
  await filter.focus();
  await filter.press("Enter");
  await filter.search(query);
  await filter.press("ArrowDown");
  await filter.press("Enter");
}

// A pick that changes the route replaces the filter, so without the refocus, focus falls to the
// document and screen readers never say the new value.
acceptance(
  "Bread crumbs | Focus after a filter changes the page",
  function (needs) {
    needs.user();
    needs.settings({ enable_new_select_controls: true, tagging_enabled: true });
    needs.pretender((server, helper) => {
      server.get("/tags/filter/search", () =>
        helper.response({
          results: [{ id: 1, name: "important", slug: "important", count: 1 }],
        })
      );
      server.get("/tag/1/l/latest.json", () =>
        helper.response(
          cloneJSON(discoveryFixtures["/tag/important/l/latest.json"])
        )
      );
      server.get("/tag/1/notifications.json", () =>
        helper.response({
          tag_notification: { id: 1, name: "important", notification_level: 1 },
        })
      );
    });

    test("picking a category from all categories keeps focus on the category filter", async function (assert) {
      await visit("/latest");

      const filter = dSelect.byIdentifier("breadcrumb-category");
      const before = filter.root();
      await pickWithKeyboard(filter, "bug");

      assert.strictEqual(currentURL(), "/c/bug/1", "the pick changed the page");
      assert.notStrictEqual(
        filter.root(),
        before,
        "the new page has a new filter"
      );
      assert
        .dom(filter.root())
        .isFocused("focus is on the category filter of the new page");
    });

    test("going back to all categories keeps focus on the category filter", async function (assert) {
      await visit("/c/bug/1");

      const filter = dSelect.byIdentifier("breadcrumb-category");
      await filter.focus();
      const before = filter.root();
      await filter.select("all-categories");

      assert.strictEqual(currentURL(), "/", "the pick changed the page");
      assert.notStrictEqual(
        filter.root(),
        before,
        "the new page has a new filter"
      );
      assert
        .dom(filter.root())
        .isFocused("focus is on the category filter of the new page");
    });

    test("picking a tag keeps focus on the tag filter", async function (assert) {
      await visit("/latest");

      const filter = dSelect.byIdentifier("breadcrumb-tag");
      const before = filter.root();
      await pickWithKeyboard(filter, "imp");

      assert.strictEqual(
        currentURL(),
        "/tag/important/1",
        "the pick changed the page"
      );
      assert.notStrictEqual(
        filter.root(),
        before,
        "the new page has a new filter"
      );
      assert
        .dom(filter.root())
        .isFocused("focus is on the tag filter of the new page");
    });

    test("a pick within one route leaves focus alone on a later page change", async function (assert) {
      await visit("/c/bug/1");

      // Feature has subcategories, so this narrows to the top-level filter.
      const filter = dSelect(".category-breadcrumb__category-selector");
      const before = filter.root();
      await pickWithKeyboard(filter, "feature");

      assert.strictEqual(
        currentURL(),
        "/c/feature/2",
        "the pick changed the category"
      );
      assert.strictEqual(filter.root(), before, "the filter stayed");

      await visit("/latest");

      assert
        .dom(filter.root())
        .isNotFocused("focus stays where the new page left it");
    });
  }
);
