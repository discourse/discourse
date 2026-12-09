import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import cleanParity from "discourse/tests/fixtures/tag-clean-parity.json";

module("Unit | Service | tag-utils", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.tagUtils = getOwner(this).lookup("service:tag-utils");
  });

  test("createContentFromInput cleans like the server", function (assert) {
    assert.strictEqual(
      this.tagUtils.createContentFromInput("rock🎸"),
      "rock",
      "an emoji is removed, as clean_tag does"
    );
  });

  test("createContentFromInput cleans every case of the shared table", function (assert) {
    const siteSettings = this.tagUtils.siteSettings;
    const mismatches = [];

    for (const row of cleanParity.cases) {
      for (const [key, value] of Object.entries(cleanParity.settings)) {
        siteSettings[key] = key in row ? row[key] : value;
      }
      const cleaned = this.tagUtils.createContentFromInput(row.input);
      if (cleaned !== row.expected) {
        mismatches.push(`${row.name}: ${JSON.stringify(cleaned)}`);
      }
    }

    assert.deepEqual(mismatches, [], "every case matches the server");
  });

  test("sortSearchResults keeps an exact match of the filter first", function (assert) {
    this.tagUtils.siteSettings.tags_sort_alphabetically = true;

    const results = [
      { name: "rock-band" },
      { name: "rock" },
      { name: "alpha" },
    ];

    assert.deepEqual(
      this.tagUtils.sortSearchResults(results, "rock").map((r) => r.name),
      ["rock", "alpha", "rock-band"]
    );
  });

  test("sortSearchResults compares the cleaned filter", function (assert) {
    this.tagUtils.siteSettings.tags_sort_alphabetically = true;

    const results = [
      { name: "rock-band" },
      { name: "alpha-rock" },
      { name: "rock" },
    ];

    assert.deepEqual(
      this.tagUtils.sortSearchResults(results, "Rock!").map((r) => r.name),
      ["rock", "alpha-rock", "rock-band"]
    );
  });

  test("createContentFromInput squeezes consecutive dashes", function (assert) {
    assert.strictEqual(
      this.tagUtils.createContentFromInput("test--tag"),
      "test-tag"
    );
    assert.strictEqual(
      this.tagUtils.createContentFromInput("multi---dash"),
      "multi-dash"
    );
    assert.strictEqual(
      this.tagUtils.createContentFromInput("a--b--c"),
      "a-b-c"
    );
  });

  test("createContentFromInput handles basic normalization", function (assert) {
    assert.strictEqual(
      this.tagUtils.createContentFromInput("  spaced  "),
      "spaced"
    );
    assert.strictEqual(
      this.tagUtils.createContentFromInput("has spaces"),
      "has-spaces"
    );
    assert.strictEqual(
      this.tagUtils.createContentFromInput("special!@chars"),
      "specialchars"
    );
  });

  test("createContentFromInput allows periods in the middle of tag names", function (assert) {
    assert.strictEqual(
      this.tagUtils.createContentFromInput("node.js"),
      "node.js"
    );
    assert.strictEqual(
      this.tagUtils.createContentFromInput(".node.js."),
      "node.js"
    );
  });

  test("createContentFromInput cleans like the server", function (assert) {
    assert.strictEqual(
      this.tagUtils.createContentFromInput("rock🎸"),
      "rock",
      "an emoji is removed, as clean_tag does"
    );
  });

  test("sortSearchResults keeps an exact match of the filter first", function (assert) {
    this.tagUtils.siteSettings.tags_sort_alphabetically = true;

    const results = [
      { name: "rock-band" },
      { name: "rock" },
      { name: "alpha" },
    ];

    assert.deepEqual(
      this.tagUtils.sortSearchResults(results, "rock").map((r) => r.name),
      ["rock", "alpha", "rock-band"]
    );
  });

  test("sortSearchResults keeps usable tags before disabled ones when sorting alphabetically", function (assert) {
    this.tagUtils.siteSettings.tags_sort_alphabetically = true;

    const results = [
      { name: "z-ready", disabled: false },
      { name: "ready-to-deploy", disabled: true },
      { name: "apple-ready", disabled: false },
      { name: "boom-ready", disabled: true },
    ];

    assert.deepEqual(
      this.tagUtils.sortSearchResults(results).map((r) => r.name),
      ["apple-ready", "z-ready", "boom-ready", "ready-to-deploy"]
    );
  });
});
