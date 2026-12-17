import { setupTest } from "ember-qunit";
import {
  applyCensoredRanges,
  censor,
  censorFn,
  censorRangesFn,
} from "pretty-text/censored-words";
import { module, test } from "qunit";

const WORD = (word, options = { case_sensitive: false }) => ({
  [`(?:\\W|^)(${word})(?=\\W|$)`]: options,
});

module("Unit | Pretty Text | Censored Words", function (hooks) {
  setupTest(hooks);

  test("censorFn returns the text unchanged without a list", function (assert) {
    assert.strictEqual(censorFn(null)("a bad word"), "a bad word");
    assert.strictEqual(censorFn([])("a bad word"), "a bad word");
  });

  test("censorFn replaces each letter of the captured word", function (assert) {
    const censorText = censorFn([WORD("bad")]);

    assert.strictEqual(
      censorText("a bad word"),
      "a &#9632;&#9632;&#9632; word",
      "keeps the surrounding text of the match"
    );
    assert.strictEqual(
      censorText("a BAD word"),
      "a &#9632;&#9632;&#9632; word",
      "matches case-insensitively by default"
    );
    assert.strictEqual(
      censorText("bad, bad"),
      "&#9632;&#9632;&#9632;, &#9632;&#9632;&#9632;",
      "replaces every occurrence"
    );
  });

  test("censorFn respects case-sensitive words", function (assert) {
    const censorText = censorFn([WORD("Bad", { case_sensitive: true })]);

    assert.strictEqual(censorText("a bad word"), "a bad word");
    assert.strictEqual(
      censorText("a Bad word"),
      "a &#9632;&#9632;&#9632; word"
    );
  });

  test("censorFn applies every word in the list", function (assert) {
    const censorText = censorFn([WORD("bad"), WORD("ugly")]);

    assert.strictEqual(
      censorText("bad and ugly"),
      "&#9632;&#9632;&#9632; and &#9632;&#9632;&#9632;&#9632;"
    );
  });

  test("censorFn uses the replacement letter", function (assert) {
    assert.strictEqual(
      censorFn([WORD("bad")], "*")("a bad word"),
      "a *** word"
    );
  });

  test("censor censors the text in one call", function (assert) {
    assert.strictEqual(censor("a bad word", [WORD("bad")], "x"), "a xxx word");
  });

  test("censorRangesFn preserves adjacent boundaries and spans containing mask characters", function (assert) {
    const adjacentRanges = censorRangesFn([
      { "(red[ ])": { case_sensitive: false } },
      { "(green)": { case_sensitive: false } },
    ]);
    assert.deepEqual(adjacentRanges("red green end"), [
      { start: 0, end: 4 },
      { start: 4, end: 9 },
    ]);

    const literalSquareRanges = censorRangesFn([
      { "(red.green)": { case_sensitive: false } },
    ]);
    assert.deepEqual(literalSquareRanges("red\u25a0green"), [
      { start: 0, end: 9 },
    ]);
    assert.strictEqual(
      applyCensoredRanges("red\u25a0green", [{ start: 0, end: 9 }], "\u25a0"),
      "\u25a0".repeat(9)
    );
  });

  test("censorRangesFn and censorFn use exact capture indices for repeated text and assertions", function (assert) {
    const repeatedRule = [{ "go (go)": { case_sensitive: false } }];
    assert.deepEqual(censorRangesFn(repeatedRule)("go go"), [
      { start: 3, end: 5 },
    ]);
    assert.strictEqual(censorFn(repeatedRule, "*")("go go"), "go **");

    const lookaheadRule = [{ "(?=(cat))": { case_sensitive: false } }];
    assert.deepEqual(censorRangesFn(lookaheadRule)("cat"), [
      { start: 0, end: 3 },
    ]);
    assert.strictEqual(censorFn(lookaheadRule, "*")("cat"), "***");
    assert.deepEqual(censorRangesFn(lookaheadRule)("a cat"), [
      { start: 2, end: 5 },
    ]);
    assert.strictEqual(censorFn(lookaheadRule, "*")("a cat"), "a ***");

    const lookbehindRule = [{ "(?<=(cat))": { case_sensitive: false } }];
    assert.deepEqual(censorRangesFn(lookbehindRule)("cat"), [
      { start: 0, end: 3 },
    ]);
    assert.strictEqual(censorFn(lookbehindRule, "*")("cat"), "***");
  });
});
