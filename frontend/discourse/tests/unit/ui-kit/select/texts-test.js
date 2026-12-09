import { tracked } from "@glimmer/tracking";
import { click, render, settled } from "@ember/test-helpers";
import { hbs } from "ember-cli-htmlbars";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { customizeSelects } from "discourse/tests/helpers/ui-kit/select/select-customization-helpers";
import {
  SelectTextNotices,
  SelectTextResolver,
} from "discourse/ui-kit/select/-internals/engine/select-texts";
import DSelect from "discourse/ui-kit/select/d-select";
import {
  DEFAULT_SELECT_TEXTS,
  renderSelectText,
} from "discourse/ui-kit/select/select-engine";
import I18n, { i18n } from "discourse-i18n";

const LOCALES = {
  placeholder: "placeholder",
  addMorePlaceholder: "add_placeholder",
  searchPlaceholder: "search_placeholder",
  ariaLabel: "aria_label",
  labelWithValue: "label_with_value",
  labelWithCount: "label_with_count",
  footerLabel: "footer_label",
  clear: "clear",
  clearAll: "clear_all",
  selectionCleared: "selection_cleared",
  minChars: "min_chars",
  maximum: "maximum",
  minimum: "minimum",
  removeHint: "remove_hint",
  lockedHint: "locked_hint",
  chipsLabel: "chips_label",
  stripLabel: "strip_label",
  removeSelected: "remove_selected",
  chipsHint: "chips_hint",
  selectedOptionsHint: "selected_options_hint",
  selectedCount: "selected_count",
  updatingSelection: "updating_selection",
  optionSelected: "option_selected",
  optionAdded: "option_added",
  optionsAdded: "options_added",
  optionsNotAddedHeld: "options_not_added_held",
  optionsNotAddedLimit: "options_not_added_limit",
  bulkAddSummary: "bulk_add_summary",
  allAlreadySelected: "all_already_selected",
  optionRemoved: "option_removed",
  optionsRemoved: "options_removed",
  loadError: "load_error",
  retry: "retry",
  unresolvedValue: "unresolved_value",
  resultsCount: "results_count",
  resultsLoaded: "results_loaded",
  maxLoaded: "max_loaded",
  stillLoading: "still_loading",
  loadingMore: "loading_more",
  loadingComplete: "loading_complete",
  createOption: "create_option",
};

const VALUES = {
  item: "Apple",
  label: "Fruit",
  value: "Banana",
  count: 2,
  selected: 1,
  added: "accepted",
  not_added: "held",
  results: "3 results",
  query: "b",
};

/** Captures the same final snapshot a consumer's content customization receives. */
async function snapshot(context, configuration = {}) {
  const captured = tracked(undefined);
  customizeSelects((selects) =>
    selects.forIdentifier("texts-unit", (spec) =>
      spec.content((items, resolved) => {
        captured.value = resolved.config;
        return items;
      })
    )
  );
  context.Select = DSelect;
  context.configuration = tracked(configuration);
  await render(hbs`
    <this.Select
      @identifier="texts-unit"
      @options={{this.configuration.value.options}}
      @kind="texts-unit-kind"
      @kindTexts={{this.configuration.value.kindTexts}}
      @kindTextWrappers={{this.configuration.value.wrappers}}
      @multiple={{this.configuration.value.multiple}}
      @texts={{this.configuration.value.texts}}
    />
  `);
  await click(".d-select__trigger");
  return captured.value;
}

module("Unit | ui-kit | select | texts", function (hooks) {
  setupRenderingTest(hooks);

  test("DEFAULT_SELECT_TEXTS is frozen and lists exactly the engine keys", function (assert) {
    assert.true(Object.isFrozen(DEFAULT_SELECT_TEXTS), "the map is immutable");
    assert.deepEqual(
      Object.keys(DEFAULT_SELECT_TEXTS).sort(),
      [
        ...Object.keys(LOCALES),
        "caption",
        "noResults",
        "typeHint",
        "compactCount",
        "moreChips",
        "noneLabel",
        "loadingLabel",
        "filteredResults",
        "filteredResultsAll",
        "selectedOfResults",
        "noneOfResultsSelected",
      ].sort(),
      "no default is missing or accidentally added"
    );
  });

  test("defaults render the documented locale map and the newer strings", async function (assert) {
    const options = await snapshot(this);
    assert.strictEqual(
      typeof options,
      "object",
      "a real select published its resolved config"
    );
    for (const [key, locale] of Object.entries(LOCALES)) {
      assert.strictEqual(
        renderSelectText(options, key, VALUES),
        i18n(`d_select.${locale}`, VALUES),
        `${key} preserves its existing translation`
      );
    }
    for (const [key, expected] of Object.entries({
      compactCount: "2",
      moreChips: "+2",
      noneLabel: "None",
      loadingLabel: "Loading…",
      filteredResults: "3 results for “b”, 1",
      filteredResultsAll: "3 results, 1",
      selectedOfResults: "2 of them selected",
      noneOfResultsSelected: "none of them selected",
      noResults: "No results for “b”",
      typeHint: "",
    })) {
      assert.strictEqual(
        renderSelectText(options, key, VALUES),
        expected,
        `${key} has its contracted default`
      );
    }
  });

  test("the default noResults text names a query only when there is one", async function (assert) {
    const options = await snapshot(this);

    for (const values of [{}, { query: "" }, { query: "   " }]) {
      assert.strictEqual(
        renderSelectText(options, "noResults", values),
        "No results found",
        `no query in ${JSON.stringify(values)}`
      );
    }
    assert.strictEqual(
      renderSelectText(options, "noResults", { query: " kiwi " }),
      "No results for “kiwi”",
      "the query is trimmed"
    );
  });

  test("the multiple default placeholder uses add_placeholder", async function (assert) {
    const options = await snapshot(this, { multiple: true });
    assert.strictEqual(
      renderSelectText(options, "placeholder"),
      i18n("d_select.add_placeholder"),
      "multiple selects use the add prompt"
    );
  });

  test("a retained snapshot preserves its multiple context", async function (assert) {
    const options = await snapshot(this, {
      kindTexts: { recipeText: (_values, context) => String(context.multiple) },
    });
    this.configuration.value = { ...this.configuration.value, multiple: true };
    await settled();
    assert.strictEqual(
      renderSelectText(options, "placeholder"),
      i18n("d_select.placeholder"),
      "old defaults use the snapshot's single-select state"
    );
    assert.strictEqual(
      renderSelectText(options, "recipeText"),
      "false",
      "old functions use the snapshot's multiple context"
    );
  });

  test("every engine key accepts the string, translation and function forms", async function (assert) {
    const keys = [
      ...Object.keys(LOCALES),
      "noResults",
      "typeHint",
      "compactCount",
      "moreChips",
      "noneLabel",
      "loadingLabel",
    ];
    for (const form of ["string", "translation", "function"]) {
      const texts = Object.fromEntries(
        keys.map((key) => [
          key,
          form === "translation"
            ? { translationKey: "d_select.retry" }
            : form === "function"
              ? () => `custom ${key}`
              : `custom ${key}`,
        ])
      );
      const options = await snapshot(this, { texts });
      for (const key of keys) {
        assert.strictEqual(
          renderSelectText(options, key, VALUES),
          form === "translation" ? i18n("d_select.retry") : `custom ${key}`,
          `${form}: ${key} accepts ${form}`
        );
      }
    }
  });

  test("translation objects receive interpolation values and plural counts", async function (assert) {
    const options = await snapshot(this, {
      kindTexts: {
        recipeText: { translationKey: "d_select.options_added" },
      },
    });
    for (const count of [1, 3]) {
      assert.strictEqual(
        renderSelectText(options, "recipeText", { count }),
        i18n("d_select.options_added", { count }),
        `numeric count ${count} reaches i18n`
      );
    }
  });

  test("nullish texts and nullish function results defer while empty is final", async function (assert) {
    for (const [name, wrap] of [
      ["value", (text) => text],
      ["function", (text) => () => text],
    ]) {
      const options = await snapshot(this, {
        kindTexts: {
          nullText: "lower null",
          undefinedText: "lower undefined",
          emptyText: "lower empty",
        },
        texts: {
          nullText: wrap(null),
          undefinedText: wrap(undefined),
          emptyText: wrap(""),
        },
      });
      assert.strictEqual(
        renderSelectText(options, "nullText"),
        "lower null",
        `${name}: null hands back to the previous layer`
      );
      assert.strictEqual(
        renderSelectText(options, "undefinedText"),
        "lower undefined",
        `${name}: undefined hands back too`
      );
      assert.strictEqual(
        renderSelectText(options, "emptyText"),
        "",
        `${name}: an empty text is final`
      );
    }
  });

  test("function values receive values and the select context", async function (assert) {
    const seen = sinon.spy(
      (values, context) =>
        `${context.kind}/${context.identifier}/${context.multiple}/${values.count}`
    );
    const options = await snapshot(this, {
      multiple: true,
      kindTexts: { recipeText: seen },
    });
    assert.strictEqual(
      renderSelectText(options, "recipeText", { count: 7 }),
      "texts-unit-kind/texts-unit/true/7",
      "the public context names the select"
    );
    assert.deepEqual(
      seen.lastCall.args[0],
      { count: 7 },
      "the function gets the supplied values"
    );
    assert.strictEqual(
      typeof seen.lastCall.args[1].text,
      "function",
      "the context exposes text"
    );
    assert.strictEqual(
      renderSelectText(options, "recipeText"),
      "texts-unit-kind/texts-unit/true/undefined",
      "omitted values become an empty object"
    );
  });

  test("text(ownKey) decorates the immediately lower layer", async function (assert) {
    const options = await snapshot(this, {
      kindTexts: { recipeText: "base" },
      texts: {
        recipeText: (_values, context) => `call(${context.text("recipeText")})`,
      },
    });
    assert.strictEqual(
      renderSelectText(options, "recipeText"),
      "call(base)",
      "self lookup does not recurse or skip the recipe"
    );
  });

  test("text(otherKey) reads merged unwrapped text and explicit values", async function (assert) {
    const options = await snapshot(this, {
      kindTexts: { recipeText: "base", sibling: "recipe sibling" },
      texts: {
        sibling: (values) => `sibling ${values.count}`,
        recipeText: (_values, context) => context.text("sibling", { count: 9 }),
      },
      wrappers: { sibling: (final) => `wrapped ${final}` },
    });
    assert.strictEqual(
      renderSelectText(options, "recipeText", { count: 2 }),
      "sibling 9",
      "cross lookup sees the call-site entry without its wrapper"
    );
    assert.strictEqual(
      renderSelectText(options, "sibling", { count: 2 }),
      "wrapped sibling 2",
      "a direct render still wraps that key"
    );
  });

  test("text(otherKey) also accepts omitted values", async function (assert) {
    const options = await snapshot(this, {
      kindTexts: {
        recipeText: (_values, context) => context.text("searchPlaceholder"),
      },
      texts: { searchPlaceholder: "Merged search" },
      wrappers: { searchPlaceholder: (final) => `Wrapped ${final}` },
    });
    assert.strictEqual(
      renderSelectText(options, "recipeText"),
      "Merged search",
      "a bare cross-key lookup returns the merged unwrapped text"
    );
  });

  test("a wrapper runs once per render and sees final through text(ownKey)", async function (assert) {
    const wrap = sinon.spy(
      (final, values, context) =>
        `${final}/${context.text("recipeText")}/${values.count}/${context.multiple}`
    );
    const options = await snapshot(this, {
      kindTexts: { recipeText: "recipe" },
      texts: { recipeText: "call" },
      wrappers: { recipeText: wrap },
    });
    wrap.resetHistory();
    assert.strictEqual(
      renderSelectText(options, "recipeText", { count: 4 }),
      "call/call/4/false",
      "wrapper self lookup returns the merged final"
    );
    assert.strictEqual(
      wrap.callCount,
      1,
      "self lookup does not run the wrapper twice"
    );
  });

  test("a wrapper is called with an empty final and can supply text", async function (assert) {
    const wrap = sinon.spy((final) => `guidance(${final})`);
    const options = await snapshot(this, {
      kindTexts: { recipeText: "recipe" },
      texts: { recipeText: "" },
      wrappers: { recipeText: wrap },
    });
    wrap.resetHistory();
    assert.strictEqual(
      renderSelectText(options, "recipeText"),
      "guidance()",
      "empty final still enters the wrapper"
    );
    assert.true(
      wrap.calledOnceWith(""),
      "the wrapper receives exactly one empty final"
    );
  });

  test("a wrapper returning null or undefined defers to final", async function (assert) {
    for (const result of [null, undefined]) {
      const options = await snapshot(this, {
        kindTexts: { recipeText: "final" },
        wrappers: { recipeText: () => result },
      });
      assert.strictEqual(
        renderSelectText(options, "recipeText"),
        "final",
        `${result}: a nullish wrapper result preserves final`
      );
    }
  });

  test("renderSelectText without a snapshot uses the defaults and warns once", function (assert) {
    const warn = sinon.stub(console, "warn");
    const first = renderSelectText({}, "noResults");
    renderSelectText({}, "noResults");

    assert.strictEqual(first, i18n("d_select.no_results"));
    assert.strictEqual(
      warn.args.filter(([message]) =>
        String(message).includes("needs a resolved config snapshot")
      ).length,
      1,
      "repeated calls warn once"
    );
  });

  test("renderSelectText asserts for a throwing, non-string or cyclic text", async function (assert) {
    for (const [name, makeText] of [
      [
        "a throwing function",
        () => () => {
          throw new Error("text failure");
        },
      ],
      ["a non-string function result", () => () => 42],
      [
        "a real cycle between texts",
        () => (_values, context) => context.text("sibling"),
      ],
    ]) {
      const invalid = tracked(false);
      const text = makeText();
      const options = await snapshot(this, {
        kindTexts: {
          recipeText: (values, context) =>
            invalid.value ? text(values, context) : "valid",
          sibling: (_values, context) => context.text("recipeText"),
        },
      });
      invalid.value = true;
      assert.throws(
        () => renderSelectText(options, "recipeText"),
        /Assertion Failed/i,
        `${name}: the renderer raises an Ember development assertion`
      );
    }
  });

  test("a wrapper that throws or returns a non-string asserts", async function (assert) {
    for (const [name, wrap] of [
      [
        "throws",
        () => {
          throw new Error("recipeText wrapper failure");
        },
      ],
      ["returns a non-string", () => 42],
    ]) {
      const options = await snapshot(this, {
        kindTexts: { recipeText: "valid" },
        wrappers: { recipeText: wrap },
      });
      assert.throws(
        () => renderSelectText(options, "recipeText"),
        /Assertion Failed/i,
        `${name}: wrapper errors follow the function validation rule`
      );
    }
  });
});

module("Unit | ui-kit | select | texts | locale", function () {
  test("texts that show a count are plural keys", function (assert) {
    for (const key of [
      "d_select.label_with_count",
      "d_select.selected_count",
      "d_select.options_added",
      "d_select.min_chars",
      "d_select.maximum",
      "d_select.minimum",
    ]) {
      assert.deepEqual(
        Object.keys(I18n.lookup(key) ?? {}).sort(),
        ["one", "other"],
        `${key} has one and other forms`
      );
    }
  });

  test("the unused expand text is gone", function (assert) {
    assert.strictEqual(I18n.lookup("d_select.expand"), undefined);
  });
});

module("Unit | ui-kit | select | texts | fallback", function (hooks) {
  setupRenderingTest(hooks);

  /** A resolver over `texts` layers, lowest first, recording what it reports. */
  function resolver(
    layers,
    { notices = new SelectTextNotices(), wrappers } = {}
  ) {
    const reported = [];
    const instance = new SelectTextResolver({
      layers,
      wrappers,
      kind: undefined,
      identifier: undefined,
      multiple: false,
      notices,
      report: (message) => reported.push(message),
    });
    return { instance, reported };
  }

  test("an empty required text falls back to the text below it", function (assert) {
    for (const [name, layers, wrappers, expected] of [
      [
        "a lower layer",
        [{ clear: "Erase" }, { clear: "" }],
        undefined,
        "Erase",
      ],
      ["no lower layer", [{ clear: "" }], undefined, i18n("d_select.clear")],
      ["a wrapper", [{ clear: "Erase" }], { clear: () => "" }, "Erase"],
    ]) {
      const { instance, reported } = resolver(layers, { wrappers });

      assert.strictEqual(
        instance.render("clear"),
        expected,
        `${name}: the text below the empty one wins`
      );
      assert.strictEqual(
        reported.length,
        1,
        `${name}: the empty text is reported`
      );
    }
  });

  test("a broken text is reported once per select", function (assert) {
    const notices = new SelectTextNotices();
    const broken = {
      noResults: () => {
        throw new Error("broken");
      },
    };
    const { instance, reported } = resolver([broken], { notices });

    instance.render("noResults");
    instance.render("noResults");
    assert.strictEqual(reported.length, 1, "a second read reports nothing");

    const other = resolver([broken], { notices });
    other.instance.render("noResults");
    assert.strictEqual(
      other.reported.length,
      0,
      "a later snapshot of the same select reports nothing either"
    );
  });

  test("each select and each broken key reports on its own", function (assert) {
    const broken = () => {
      throw new Error("broken");
    };
    const first = resolver([{ noResults: broken, retry: broken }]);
    const second = resolver([{ noResults: broken }]);

    first.instance.render("noResults");
    first.instance.render("retry");
    second.instance.render("noResults");

    assert.strictEqual(first.reported.length, 2, "one report per key");
    assert.strictEqual(second.reported.length, 1, "another select reports too");
  });

  test("a text reading its own key gets the layer below with the values it passes", function (assert) {
    const { instance } = resolver([
      { minimum: (values) => `at least ${values.count}` },
      {
        minimum: (values, context) =>
          `${context.text("minimum", { count: values.count - 1 })} / ${context.text("minimum")}`,
      },
    ]);

    assert.strictEqual(
      instance.render("minimum", { count: 3 }),
      "at least 2 / at least 3",
      "passed values reach the layer below; no values keeps the original ones"
    );
  });
});
