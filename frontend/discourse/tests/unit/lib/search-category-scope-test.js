import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { categoryIdsFromSearchFilters } from "discourse/lib/search";
import Category from "discourse/models/category";
import Site from "discourse/models/site";

module("Unit | Lib | search-category-scope", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    const categories = [
      { id: 101, slug: "franchise", name: "Franchise" },
      {
        id: 102,
        slug: "franchise-hub",
        name: "Franchise Hub",
        parent_category_id: 101,
      },
      {
        id: 103,
        slug: "board",
        name: "Franchise Board Discussion",
        parent_category_id: 102,
      },
      { id: 104, slug: "other", name: "Other" },
      { id: 105, slug: "board", name: "Other Board", parent_category_id: 104 },
      { id: 106, slug: "elite", name: "Elite" },
      { id: 107, slug: "%C3%A9quipe", name: "Team" },
      { id: 108, slug: "", name: "Empty Slug" },
      { id: 109, slug: null, name: "Null Slug" },
    ].map((category) => Site.current().updateCategory(category));
    sinon.stub(Category, "list").returns(categories);
  });

  for (const [term, expected] of [
    ["foo", null],
    ["in:title foo", null],
    ["@user foo", null],
    ["tags:x foo", null],
    ["#franchise", [101, 102, 103]],
    ["#franchise:", [101, 102, 103]],
    ["#franchise::", [101, 102, 103]],
    ["#=franchise:", [101]],
    ['"#franchise"', [101, 102, 103]],
    ["#=franchise", [101]],
    ["#franchise-hub:board", [103]],
    ["#other:board", [105]],
    ["#franchise:board", []],
    ["#franchise-hub:board:x", [103]],
    ["#franchise::tag", []],
    ["#board", [103]],
    ["#ÉLITE", [106]],
    ["category:%c3%a9quipe", [107]],
    ["category:équipe", []],
    ['category:"Franchise Board Discussion"', [103]],
    ["category:101", [101, 102, 103]],
    ["categories:101,104", [101, 102, 103, 104, 105]],
    ["categories:=101", [101]],
    ["categories:99999,101", [101, 102, 103]],
    ["categories:99999", []],
    ["#franchise #other", []],
    ["#franchise category:102", [102, 103]],
    ["#nope foo", []],
    ["categories:board", [103, 105]],
    ["categories:101,", [101, 102, 103]],
    ["#:", []],
    ["#=", []],
    ["categories:,", []],
    [undefined, null],
  ]) {
    test(`category scope for ${term}`, function (assert) {
      assert.deepEqual(
        categoryIdsFromSearchFilters(term),
        expected,
        "resolves the expected category scope"
      );
    });
  }
});
