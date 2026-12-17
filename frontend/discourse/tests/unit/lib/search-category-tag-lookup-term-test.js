import { module, test } from "qunit";
import { categoryTagLookupTerm } from "discourse/lib/search";

module("Unit | Utility | search | categoryTagLookupTerm", function () {
  const cases = [
    ["re:invent", "re:invent"],
    ["  re:invent  ", "re:invent"],
    ["re:invent keyboard", "keyboard"],
    ["#bug", ""],
    ["category:bug", ""],
    ["#bug re:invent", ""],
    ["@searcher", "@searcher"],
    ["in:title", "in:title"],
    ["keyboard", "keyboard"],
    ['"re:invent"   in:title', "re:invent in:title"],
    [undefined, ""],
  ];

  for (const [term, expected] of cases) {
    test(`lookup term for ${JSON.stringify(term)}`, function (assert) {
      assert.strictEqual(
        categoryTagLookupTerm(term),
        expected,
        "keeps the expected name terms"
      );
    });
  }
});
