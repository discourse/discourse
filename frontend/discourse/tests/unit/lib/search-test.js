import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  isInvalidRange,
  replaceSearchTermFilter,
  validateSearchRangeFilters,
} from "discourse/lib/search";

module("Unit | Lib | search", function (hooks) {
  setupTest(hooks);

  test("isInvalidRange validates numeric min/max bounds", function (assert) {
    assert.true(
      isInvalidRange("500", "100"),
      "flags when min is greater than max"
    );
    assert.true(
      isInvalidRange("1", "0"),
      "flags when min is greater than zero max"
    );
    assert.false(
      isInvalidRange("100", "500"),
      "allows when min is less than max"
    );
    assert.false(
      isInvalidRange("9", "100"),
      "compares numerically rather than lexicographically"
    );
    assert.false(isInvalidRange("100", "100"), "allows equal min and max");
    assert.false(isInvalidRange("0", "0"), "allows zero min and zero max");
    assert.false(isInvalidRange("500", null), "allows min without max");
    assert.false(isInvalidRange(null, "100"), "allows max without min");
    assert.false(isInvalidRange("", "100"), "allows empty min string");
    assert.false(isInvalidRange("500", ""), "allows empty max string");
    assert.false(isInvalidRange("abc", "100"), "ignores non-numeric values");
  });

  test("replaceSearchTermFilter replaces, removes, or appends a filter", function (assert) {
    assert.strictEqual(
      replaceSearchTermFilter("a status:open b", /^status:/, "status:closed"),
      "a status:closed b"
    );
    assert.strictEqual(
      replaceSearchTermFilter("a status:open b", /^status:/, null),
      "a b"
    );
    assert.strictEqual(
      replaceSearchTermFilter("status:open b", /^status:/, null),
      "b"
    );
    assert.strictEqual(
      replaceSearchTermFilter("a", /^status:/, "status:closed"),
      "a status:closed"
    );
  });

  test("validateSearchRangeFilters checks posts and views filters", function (assert) {
    assert.deepEqual(
      validateSearchRangeFilters(""),
      { invalidPostsRange: false, invalidViewsRange: false },
      "returns valid for empty search term"
    );

    assert.deepEqual(
      validateSearchRangeFilters("discourse min_posts:10 max_posts:100"),
      { invalidPostsRange: false, invalidViewsRange: false },
      "allows valid posts range"
    );

    assert.deepEqual(
      validateSearchRangeFilters("discourse min_posts:500 max_posts:100"),
      { invalidPostsRange: true, invalidViewsRange: false },
      "flags invalid posts range"
    );

    assert.deepEqual(
      validateSearchRangeFilters("discourse min_views:500 max_views:100"),
      { invalidPostsRange: false, invalidViewsRange: true },
      "flags invalid views range"
    );

    assert.deepEqual(
      validateSearchRangeFilters(
        "MIN_POSTS:500 MAX_POSTS:100 min_views:200 max_views:50"
      ),
      { invalidPostsRange: true, invalidViewsRange: true },
      "flags both ranges and matches prefixes case-insensitively"
    );

    assert.deepEqual(
      validateSearchRangeFilters('"min_posts:500 max_posts:100"'),
      { invalidPostsRange: false, invalidViewsRange: false },
      "ignores filter-like text inside quoted phrases"
    );
  });
});
