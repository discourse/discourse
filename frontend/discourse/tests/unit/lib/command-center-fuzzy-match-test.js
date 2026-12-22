import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  fuzzyMatch,
  highlightSegments,
  scoreCommandItem,
} from "discourse/static/command-center/fuzzy-match";

module("Unit | Lib | command-center-fuzzy-match", function (hooks) {
  setupTest(hooks);

  test("ranks exact, prefix, word boundary, substring, and subsequence matches", function (assert) {
    const exact = fuzzyMatch("latest", "Latest");
    const prefix = fuzzyMatch("late", "Latest topics");
    const boundary = fuzzyMatch("topic", "New topic");
    const handle = fuzzyMatch("alice", "@alice");
    const substring = fuzzyMatch("opic", "New topic");
    const acronym = fuzzyMatch("nt", "New topic");
    const noMatch = fuzzyMatch("xyz", "New topic");

    assert.strictEqual(exact.matchType, "exact", "tags exact matchType");
    assert.strictEqual(prefix.matchType, "prefix", "tags prefix matchType");
    assert.strictEqual(
      boundary.matchType,
      "boundary",
      "tags boundary matchType"
    );
    assert.strictEqual(
      handle.matchType,
      "boundary",
      "treats @ as a word boundary for handle matches"
    );
    assert.strictEqual(
      substring.matchType,
      "substring",
      "tags substring matchType"
    );
    assert.strictEqual(
      acronym.matchType,
      "subsequence",
      "tags subsequence matchType"
    );

    assert.true(
      exact.score > prefix.score,
      "exact match ranks higher than prefix"
    );
    assert.true(
      prefix.score > boundary.score,
      "prefix match ranks higher than word boundary"
    );
    assert.true(
      boundary.score > substring.score,
      "word boundary match ranks higher than mid-word substring"
    );
    assert.true(
      substring.score > acronym.score,
      "contiguous substring ranks higher than acronym subsequence"
    );
    assert.strictEqual(noMatch, null, "non-matching query returns null");
    assert.deepEqual(
      acronym.ranges,
      [
        [0, 1],
        [4, 5],
      ],
      "captures matched character ranges for subsequence"
    );
  });

  test("anchors subsequence matching to word boundaries to avoid mid-word noise", function (assert) {
    assert.strictEqual(
      fuzzyMatch("repo", "Preferences › Profile"),
      null,
      "does not match mid-word letters scattered across words"
    );
    assert.strictEqual(
      fuzzyMatch("repo", "Appearance › Themes & components"),
      null,
      "does not match mid-word letters in unrelated admin labels"
    );
    assert.notStrictEqual(
      fuzzyMatch("bklog", "Advanced › Backups › Logs"),
      null,
      "matches subsequence anchored at word boundaries across segments"
    );
    assert.notStrictEqual(
      fuzzyMatch("wrd", "Watched words"),
      null,
      "matches subsequence anchored at a later word boundary"
    );
  });

  test("highlightSegments splits plain and matched text safely", function (assert) {
    const segments = highlightSegments("New <topic>", [
      [0, 1],
      [4, 5],
    ]);

    assert.deepEqual(
      segments,
      [
        { text: "N", match: true },
        { text: "ew ", match: false },
        { text: "<", match: true },
        { text: "topic>", match: false },
      ],
      "preserves exact text slices without mutating HTML characters"
    );

    assert.deepEqual(
      highlightSegments("Bookmarks", []),
      [{ text: "Bookmarks", match: false }],
      "returns single unmatched segment when ranges are empty"
    );
  });

  test("scoreCommandItem handles multi-token queries and field weighting", function (assert) {
    const labelHit = scoreCommandItem(
      { label: "Dark mode", subtitle: "Appearance", keywords: ["theme"] },
      "dark"
    );
    const subtitleHit = scoreCommandItem(
      { label: "Switch theme", subtitle: "Dark mode", keywords: [] },
      "dark"
    );
    const keywordHit = scoreCommandItem(
      { label: "Appearance", subtitle: "Settings", keywords: ["dark"] },
      "dark"
    );

    assert.true(
      labelHit.score > subtitleHit.score,
      "label matches score higher than subtitle matches"
    );
    assert.true(
      subtitleHit.score > keywordHit.score,
      "subtitle matches score higher than keyword matches"
    );

    const multi = scoreCommandItem(
      {
        label: "Switch to dark mode",
        subtitle: "Appearance",
        keywords: ["color"],
      },
      "dark color"
    );
    assert.notStrictEqual(
      multi,
      null,
      "matches across label and keywords for multiple tokens"
    );
    assert.deepEqual(
      multi.labelRanges,
      [[10, 14]],
      "collects highlight ranges from label-matching tokens"
    );

    const failedMulti = scoreCommandItem(
      { label: "Dark mode", subtitle: "Appearance", keywords: [] },
      "dark missing"
    );
    assert.strictEqual(
      failedMulti,
      null,
      "returns null when any token fails to match"
    );

    const subtitleSubsequenceNoise = scoreCommandItem(
      {
        label: "Post limits",
        subtitle: "Maximum characters per post",
        keywords: ["minimum count policy"],
      },
      "mcp"
    );
    assert.strictEqual(
      subtitleSubsequenceNoise,
      null,
      "does not match scattered subsequences inside subtitle or keywords"
    );

    const subtitleSubstringHit = scoreCommandItem(
      {
        label: "Model protocol",
        subtitle: "Configure mcp server integration",
        keywords: ["model context mcp"],
      },
      "mcp"
    );
    assert.notStrictEqual(
      subtitleSubstringHit,
      null,
      "matches contiguous substring inside subtitle or keywords"
    );
  });

  test("assigns direct, word, and partial matchTier across labels, breadcrumbs, subtitles, and tokens", function (assert) {
    assert.strictEqual(
      scoreCommandItem({ label: "elena", subtitle: "Elena" }, "elena")
        .matchTier,
      3,
      "assigns direct tier for exact label match"
    );
    assert.strictEqual(
      scoreCommandItem({ label: "elena_m", subtitle: "Elena M" }, "elena")
        .matchTier,
      3,
      "assigns direct tier for prefix label match"
    );
    assert.strictEqual(
      scoreCommandItem(
        { label: "Preferences › Security", subtitle: "Account" },
        "security"
      ).matchTier,
      3,
      "assigns direct tier for prefix match on composite breadcrumb leaf"
    );
    assert.strictEqual(
      scoreCommandItem({ label: "erossi", subtitle: "Elena Rossi" }, "elena")
        .matchTier,
      2,
      "assigns word tier when query directly matches subtitle"
    );
    assert.strictEqual(
      scoreCommandItem({ label: "Meet Elena today", subtitle: "" }, "elena")
        .matchTier,
      2,
      "assigns word tier for word-boundary label match"
    );
    assert.strictEqual(
      scoreCommandItem({ label: "Helena", subtitle: "" }, "elena").matchTier,
      1,
      "assigns partial tier for mid-word substring match"
    );
    assert.strictEqual(
      scoreCommandItem({ label: "Site Logo", keywords: ["elena"] }, "elena")
        .matchTier,
      1,
      "assigns partial tier for keyword-only match"
    );
    assert.strictEqual(
      scoreCommandItem({ label: "Watched words", subtitle: "" }, "wrd")
        .matchTier,
      1,
      "assigns partial tier for subsequence match"
    );
    assert.strictEqual(
      scoreCommandItem({ label: "New topic", subtitle: "" }, "new topic")
        .matchTier,
      3,
      "assigns direct tier when multi-token query prefixes full label"
    );
    assert.strictEqual(
      scoreCommandItem(
        { label: "New topic", keywords: ["compose"] },
        "new compose"
      ).matchTier,
      1,
      "uses lowest token tier when second token only matches keywords"
    );
  });

  test("folds diacritics and accents while preserving highlight ranges on the original text", function (assert) {
    const cafeMatch = fuzzyMatch("cafe", "Café");
    assert.notStrictEqual(
      cafeMatch,
      null,
      "matches unaccented query against Café"
    );
    assert.deepEqual(
      highlightSegments("Café", cafeMatch.ranges),
      [{ text: "Café", match: true }],
      "highlights exact accented character span"
    );

    const settingsMatch = fuzzyMatch("parametres", "Paramètres généraux");
    assert.notStrictEqual(
      settingsMatch,
      null,
      "matches unaccented query against Paramètres"
    );
    assert.deepEqual(
      highlightSegments("Paramètres généraux", settingsMatch.ranges),
      [
        { text: "Paramètres", match: true },
        { text: " généraux", match: false },
      ],
      "preserves UTF-16 highlight offsets across accented characters"
    );

    const combining = "Cafe\u0301";
    const combiningMatch = fuzzyMatch("cafe", combining);
    assert.notStrictEqual(
      combiningMatch,
      null,
      "matches unaccented query against decomposed NFD string"
    );
    assert.deepEqual(
      highlightSegments(combining, combiningMatch.ranges),
      [{ text: combining, match: true }],
      "keeps trailing combining accent attached in highlighted segment"
    );

    assert.notStrictEqual(
      scoreCommandItem(
        { label: "Résumé des paramètres", subtitle: "" },
        "resume"
      ),
      null,
      "scores multi-accent labels with ASCII search terms"
    );

    assert.strictEqual(
      fuzzyMatch("café", "Cafe\u0301").score,
      fuzzyMatch("café", "Café").score,
      "does not apply fold penalty between NFC and NFD equivalents"
    );
    assert.true(
      fuzzyMatch("cafe", "Café").score < fuzzyMatch("café", "Café").score,
      "still penalizes folded ASCII query relative to exact accented match"
    );
    assert.strictEqual(
      fuzzyMatch("\u0301", "Settings"),
      null,
      "returns null for combining-marks-only query"
    );
  });
});
