import { module, test } from "qunit";
import { stripSearchFilters } from "discourse/lib/search";

module("Unit | Utility | search | stripSearchFilters", function () {
  const cases = [
    ["#games keyboard", "keyboard"],
    ["#кириллица keyboard", "keyboard"],
    ["#parent:child x", "x"],
    ["categories:34 keyboard", "keyboard"],
    ['category:"Games General" Discussion', "Discussion"],
    ['"exact phrase" foo', "exact phrase foo"],
    ["in:title Games General Discussion", "Games General Discussion"],
    ["IN:TITLE x", "x"],
    ["l r t f x", "x"],
    ["10:30 x", "10:30 x"],
    ["@searcher", ""],
    ["  keyboard   pc  ", "keyboard pc"],
    ["keyboard", "keyboard"],
  ];

  for (const [term, expected] of cases) {
    test(`strips filters from ${JSON.stringify(term)}`, function (assert) {
      assert.strictEqual(
        stripSearchFilters(term),
        expected,
        "keeps name terms"
      );
    });
  }
});
