import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import ValidationParser from "discourse/form-kit/lib/validation-parser";

module("Unit | Lib | FormKit | ValidationParser", function (hooks) {
  setupTest(hooks);

  test("combining rules", function (assert) {
    const rules = ValidationParser.parse("required|url");

    assert.deepEqual(rules.required, { trim: false });
    assert.deepEqual(rules.url, {});
  });

  test("required", function (assert) {
    const rules = ValidationParser.parse("required");

    assert.deepEqual(rules.required, { trim: false });
  });

  test("startsWith", function (assert) {
    const rules = ValidationParser.parse("startsWith:@");

    assert.deepEqual(rules.startsWith, { prefix: "@" });
  });

  test("date rules", function (assert) {
    const rules = ValidationParser.parse(
      "dateAfterOrEqual:0002-05-22|dateBeforeOrEqual:1994-12-31"
    );

    assert.strictEqual(
      rules.dateAfterOrEqual.date.getFullYear(),
      2,
      "keeps years below 100"
    );
    assert.deepEqual(
      rules.dateBeforeOrEqual,
      { date: new Date(1994, 11, 31) },
      "preserves the rollover to January 1 in Pacific/Kiritimati"
    );
  });

  test("endsWith", function (assert) {
    const rules = ValidationParser.parse("endsWith:.com");

    assert.deepEqual(rules.endsWith, { suffix: ".com" });
  });

  test("url", function (assert) {
    const rules = ValidationParser.parse("url");

    assert.deepEqual(rules.url, {});
  });

  test("accepted", function (assert) {
    const rules = ValidationParser.parse("accepted");

    assert.deepEqual(rules.accepted, {});
  });

  test("number", function (assert) {
    const rules = ValidationParser.parse("number");

    assert.deepEqual(rules.number, {});
  });

  test("length", function (assert) {
    assert.throws(
      () => ValidationParser.parse("length"),
      "`length` rule expects min/max, eg: length:1,10"
    );

    const rules = ValidationParser.parse("length:1,10");

    assert.deepEqual(rules.length, { min: 1, max: 10 });
  });
});
