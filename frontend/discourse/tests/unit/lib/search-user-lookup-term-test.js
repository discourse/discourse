import { module, test } from "qunit";
import { userLookupTerm } from "discourse/lib/search";

module("Unit | Utility | search | userLookupTerm", function () {
  const cases = [
    ["sam", "sam"],
    ["  sam  ", "sam"],
    ["#support sam", "sam"],
    ["#support:sub sam", "sam"],
    ["category:support sam", "sam"],
    ["sam in:title status:open tags:xbox", "sam"],
    ["@sam", "sam"],
    ["#support @sam", "sam"],
    ["user:sam #support", "sam"],
    ["sam saffron #support", "sam saffron"],
    ['"sam saffron" #support', "sam saffron"],
    ["User:Sam", "Sam"],
    ['"@sam"', "sam"],
    ["@josé #support", "josé"],
    ["-user:sam sam", "sam"],
    ["sam r", "sam"],
    ["#support @", ""],
    ["user:", ""],
    ["#support", ""],
    ["in:title status:open", ""],
    [undefined, ""],
  ];

  for (const [term, expected] of cases) {
    test(`lookup term for ${JSON.stringify(term)}`, function (assert) {
      assert.strictEqual(
        userLookupTerm(term),
        expected,
        "keeps the name to search for"
      );
    });
  }
});
