import { module, test } from "qunit";
import {
  deprecatedLoaderGlobal,
  resetLoaderGlobalWarnings,
} from "discourse/lib/-internals/loader-globals";
import {
  registerUniversalDeprecationHandler,
  unregisterUniversalDeprecationHandler,
} from "discourse/lib/deprecated";
import { splitString } from "discourse/lib/utilities";
import {
  restoreCountingDeprecation,
  skipCountingDeprecation,
} from "discourse/tests/helpers/deprecation-counter";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";

module("Unit | Lib | loader-globals", function (hooks) {
  let messages;
  const capture = (message, options) => {
    if (options?.id === "discourse.loader-globals") {
      messages.push(message);
    }
  };

  hooks.beforeEach(function () {
    messages = [];
    resetLoaderGlobalWarnings();
    disableRaiseOnDeprecation();
    skipCountingDeprecation("discourse.loader-globals");
    registerUniversalDeprecationHandler(capture);
  });

  hooks.afterEach(function () {
    unregisterUniversalDeprecationHandler(capture);
    restoreCountingDeprecation("discourse.loader-globals");
    enableRaiseOnDeprecation();
    resetLoaderGlobalWarnings();
  });

  test("calls through to the real global and warns once per usage", function (assert) {
    const wrappedRequire = deprecatedLoaderGlobal("require");

    assert.strictEqual(
      wrappedRequire("discourse/lib/utilities").splitString,
      splitString
    );
    wrappedRequire("discourse/lib/utilities");

    assert.strictEqual(messages.length, 1);
    assert.true(messages[0].includes('`require("discourse/lib/utilities")`'));
  });

  test("warns on loader properties", function (assert) {
    const wrappedRequirejs = deprecatedLoaderGlobal("requirejs");

    assert.true(wrappedRequirejs.has("discourse/lib/utilities"));
    assert.true("discourse/lib/utilities" in wrappedRequirejs.entries);

    assert.strictEqual(messages.length, 2);
    assert.true(messages[0].includes("`requirejs.has`"));
    assert.true(messages[1].includes("`requirejs.entries`"));
  });

  test("ignores feature detection reads", function (assert) {
    const wrappedDefine = deprecatedLoaderGlobal("define");

    // eslint-disable-next-line no-unused-expressions
    wrappedDefine.amd;

    assert.strictEqual(messages.length, 0);
  });
});
