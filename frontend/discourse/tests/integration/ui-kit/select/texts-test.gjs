import { tracked } from "@glimmer/tracking";
import { registerWarnHandler } from "@ember/debug";
import {
  click,
  fillIn,
  find,
  findAll,
  getSettledState,
  render,
  rerender,
  resetOnerror,
  settled,
  setupOnerror,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import {
  ITEMS,
  optionWithText,
} from "discourse/tests/helpers/ui-kit/select/d-select-hosts";
import { customizeSelects } from "discourse/tests/helpers/ui-kit/select/select-customization-helpers";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import {
  SelectTextNotices,
  SelectTextResolver,
} from "discourse/ui-kit/select/-internals/engine/select-texts";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectList from "discourse/ui-kit/select/d-select-list";
import {
  DEFAULT_SELECT_TEXTS,
  renderSelectText,
  selectOption,
} from "discourse/ui-kit/select/select-engine";
import I18n, { i18n } from "discourse-i18n";

const REQUIRED = new Set([
  "ariaLabel",
  "clear",
  "clearAll",
  "retry",
  "removeSelected",
  "chipsLabel",
  "stripLabel",
  "footerLabel",
  "labelWithValue",
  "labelWithCount",
  "unresolvedValue",
  "createOption",
  "removeHint",
  "lockedHint",
  "loadError",
  "noneLabel",
  "loadingLabel",
]);

const warningSink = tracked(undefined);

registerWarnHandler((message, options, next) => {
  if (
    warningSink.value &&
    options?.id?.startsWith("discourse.d-select.texts-")
  ) {
    warningSink.value(message, options);
  } else {
    next(message, options);
  }
});

/** Records the resolved config the `texts-test` select builds its content with. */
function captureConfig() {
  const config = tracked(undefined);
  customizeSelects((selects) =>
    selects.forIdentifier("texts-test", (spec) =>
      spec.content((items, context) => {
        config.value = context.config;
        return items;
      })
    )
  );
  return config;
}

function forIdentifier(texts) {
  customizeSelects((selects) =>
    selects.forIdentifier("texts-test", (spec) =>
      spec.config(() => ({ texts }))
    )
  );
}

/** All mutable arguments belong to a controlled consumer, rather than a probe component. */
async function mount(configuration = {}) {
  if (configuration.mobile) {
    forceMobile();
  }
  const Select = configuration.list ? DSelectList : DSelect;
  const state = tracked({
    options: ITEMS,
    kind: "texts-kind",
    value: configuration.multiple || configuration.list ? [] : null,
    suppressFooter: !configuration.footer,
    ...configuration,
  });
  const onChange = (value) => {
    state.value = { ...state.value, value };
  };
  await render(
    <template>
      <span id="texts-caption">Fruit caption</span>
      <span id="texts-description">Consumer description</span>
      {{#if state.value.scrolling}}
        {{! eslint-disable-next-line ember/template-no-forbidden-elements }}
        <style>
          .texts-test-content .d-virtual-list {
            height: 160px;
            overflow-y: auto;
          }
        </style>
      {{/if}}
      <Select
        @allowCreate={{state.value.allowCreate}}
        @ariaLabelledBy={{state.value.labelledBy}}
        @clearMode={{state.value.clearMode}}
        @createOption={{state.value.createOption}}
        @debounce={{false}}
        @describedBy={{state.value.describedBy}}
        @disabled={{state.value.disabled}}
        @hideSelected={{state.value.hideSelected}}
        @identifier="texts-test"
        @kind={{state.value.kind}}
        @kindTexts={{state.value.kindTexts}}
        @kindTextWrappers={{state.value.wrappers}}
        @load={{state.value.load}}
        @loadingStatus={{state.value.loadingStatus}}
        @lockedValues={{state.value.lockedValues}}
        @maximum={{state.value.maximum}}
        @maxLoaded={{state.value.maxLoaded}}
        @maxVisibleChips={{state.value.maxVisibleChips}}
        @minChars={{state.value.minChars}}
        @minimum={{state.value.minimum}}
        @multiple={{state.value.multiple}}
        @noneOption={{state.value.noneOption}}
        @onChange={{onChange}}
        @options={{state.value.options}}
        @panelChips={{state.value.panelChips}}
        @resolveValue={{state.value.resolveValue}}
        @suppressFooter={{state.value.suppressFooter}}
        @texts={{state.value.texts}}
        @value={{state.value.value}}
        @variant={{state.value.variant}}
      >
        <:footer><span>Consumer action</span></:footer>
      </Select>
    </template>
  );
  return state;
}

function gate() {
  let release;
  const promise = new Promise((resolve) => (release = resolve));
  return { promise, resolve: (value) => release(value) };
}

function press(key, selector = "input[role='combobox']") {
  find(selector).dispatchEvent(
    new KeyboardEvent("keydown", { key, bubbles: true })
  );
}

function typeNow(value, selector = "input[role='combobox']") {
  const input = find(selector);
  input.value = value;
  input.dispatchEvent(new Event("input", { bubbles: true }));
}

async function expectAssertion(assert, action, pattern) {
  const errors = tracked([]);
  const record = (error) => (errors.value = [...errors.value, error]);
  setupOnerror(record);
  try {
    await action(() => errors.value.length > 0);
  } catch (error) {
    record(error);
  } finally {
    resetOnerror();
  }
  assert.true(
    errors.value.some(
      (error) =>
        /Assertion Failed/i.test(error.message) && pattern.test(error.message)
    ),
    `an Ember assertion identifies ${pattern}: ${errors.value.map((error) => error.message).join("; ")}`
  );
}

const SCENARIOS = {
  input: {},
  button: { variant: "button" },
  static: { variant: "static" },
  mobile: { mobile: true },
  multiInput: { multiple: true },
  multiButton: { multiple: true, variant: "button" },
  multiStatic: { multiple: true, variant: "static" },
  multiMobile: { multiple: true, mobile: true },
  held: { multiple: true, value: [1] },
  compact: { multiple: true, value: [1, 2], maxVisibleChips: 0 },
  heldCompact: { multiple: true, value: [1], maxVisibleChips: 0 },
  overflow: { multiple: true, value: [1, 2, 3], maxVisibleChips: 1 },
  heldButton: {
    multiple: true,
    value: [1],
    variant: "button",
    panelChips: true,
  },
  heldMobile: { multiple: true, value: [1], mobile: true },
  mobileButton: { multiple: true, value: [1], variant: "button", mobile: true },
  valueButton: { value: 1, variant: "button" },
  valueStaticDisabled: { value: 1, variant: "static", disabled: true },
  valueMobile: { value: 1, mobile: true },
  countButton: {
    multiple: true,
    value: [1, 2],
    maxVisibleChips: 0,
    variant: "button",
  },
  countMobile: {
    multiple: true,
    value: [1, 2],
    maxVisibleChips: 0,
    mobile: true,
  },
  captionCount: {
    multiple: true,
    value: [1, 2],
    maxVisibleChips: 0,
    labelledBy: "texts-caption",
  },
  list: { list: true },
  heldList: { list: true, value: [1] },
  descriptionInput: { describedBy: "texts-description" },
  descriptionMobile: {
    multiple: true,
    mobile: true,
    describedBy: "texts-description",
  },
  descriptionHeld: {
    multiple: true,
    value: [1],
    describedBy: "texts-description",
  },
  descriptionHeldMobile: {
    multiple: true,
    value: [1],
    mobile: true,
    describedBy: "texts-description",
  },
  descriptionSearch: { mobile: true, describedBy: "texts-description" },
  none: { noneOption: true },
  footer: { footer: true },
  minChars: { minChars: 3 },
  maximum: { multiple: true, value: [1, 2], maximum: 2 },
  minimum: { multiple: true, value: [1], minimum: 3 },
  clear: { value: 1, clearMode: "button" },
  clearAll: { multiple: true, value: [1, 2], clearMode: "button" },
  locked: { multiple: true, value: [1, 2], lockedValues: [1] },
  lockedCompact: {
    multiple: true,
    value: [1, 2],
    lockedValues: [1],
    maxVisibleChips: 0,
  },
  partialClear: {
    multiple: true,
    value: [1, 2, 3],
    lockedValues: [1],
    clearMode: "button",
  },
  unresolvedInput: { options: [], value: 404, resolveValue: () => undefined },
  unresolvedChip: {
    options: [],
    multiple: true,
    value: [404],
    resolveValue: () => undefined,
  },
  unresolvedStrip: {
    options: [],
    multiple: true,
    value: [404],
    maxVisibleChips: 0,
    resolveValue: () => undefined,
  },
  create: { allowCreate: true, createOption: (name) => ({ id: name, name }) },
  error: { load: () => Promise.reject(new Error("load failed")) },
  createEmpty: {
    allowCreate: true,
    createOption: (name) => ({ id: name, name }),
    options: [],
  },
  maxLoaded: { load: () => ({ options: ITEMS, total: 30 }), maxLoaded: 3 },
  resultsCount: { variant: "button" },
  filteredMulti: { multiple: true, value: [2] },
  filteredOpen: { multiple: true, variant: "button", value: [2] },
  filteredNone: { multiple: true, variant: "button" },
  resultsLoaded: {
    variant: "button",
    load: () => ({ options: ITEMS, hasMore: true }),
  },
};

function drawn(key, place, scenario, selector, extra = {}) {
  return { key, place, scenario, selector, ...extra };
}

function attr(key, place, scenario, selector, attribute, extra = {}) {
  return drawn(key, place, scenario, selector, { attribute, ...extra });
}

/** A placeholder drawn on the search field of the open panel. */
function panelPlaceholder(key, place, scenario) {
  return attr(key, place, scenario, ".d-select__filter", "placeholder", {
    open: true,
  });
}

function spoken(key, place, scenario, extra = {}) {
  return { key, place, scenario, announcement: true, ...extra };
}

/** Rows are uses, not keys: each host and each drawn/spoken form gets its own row. */
const USES = [
  panelPlaceholder(
    "searchPlaceholder",
    "mobile button multi panel",
    "mobileButton"
  ),
  attr(
    "ariaLabel",
    "multiple desktop input",
    "multiInput",
    ".d-select__input",
    "aria-label"
  ),
  attr(
    "ariaLabel",
    "multiple button chip panel input",
    "heldButton",
    ".d-select__filter",
    "aria-label",
    { open: true }
  ),
  attr(
    "ariaLabel",
    "multiple mobile modal input",
    "multiMobile",
    ".d-select__filter",
    "aria-label",
    { open: true }
  ),
  drawn(
    "placeholder",
    "desktop hidden description",
    "descriptionInput",
    ".d-select__input",
    { description: true }
  ),
  drawn(
    "placeholder",
    "mobile hidden description",
    "descriptionMobile",
    ".d-select__filter",
    { description: true, open: true }
  ),
  drawn(
    "addMorePlaceholder",
    "desktop hidden description",
    "descriptionHeld",
    ".d-select__input",
    { description: true }
  ),
  drawn(
    "addMorePlaceholder",
    "mobile hidden description",
    "descriptionHeldMobile",
    ".d-select__filter",
    { description: true, open: true }
  ),
  drawn(
    "searchPlaceholder",
    "mobile hidden description",
    "descriptionSearch",
    ".d-select__filter",
    { description: true, open: true }
  ),
  attr(
    "placeholder",
    "single input",
    "input",
    ".d-select__input",
    "placeholder"
  ),
  drawn("caption", "button trigger", "button", ".d-select__caption"),
  drawn("placeholder", "single button", "button", ".d-select__placeholder"),
  drawn("placeholder", "single static", "static", ".d-select__placeholder"),
  drawn(
    "placeholder",
    "single mobile trigger",
    "mobile",
    ".d-select__trigger .d-select__placeholder"
  ),
  attr(
    "placeholder",
    "multiple input",
    "multiInput",
    ".d-select__input",
    "placeholder"
  ),
  drawn(
    "placeholder",
    "multiple button",
    "multiButton",
    ".d-select__placeholder"
  ),
  drawn(
    "placeholder",
    "multiple static",
    "multiStatic",
    ".d-select__placeholder"
  ),
  drawn(
    "placeholder",
    "multiple mobile trigger",
    "multiMobile",
    ".d-select__trigger .d-select__placeholder"
  ),
  panelPlaceholder("placeholder", "multiple mobile modal input", "multiMobile"),
  attr(
    "addMorePlaceholder",
    "held desktop input",
    "held",
    ".d-select__input",
    "placeholder"
  ),
  attr(
    "addMorePlaceholder",
    "compact desktop input",
    "compact",
    ".d-select__input",
    "placeholder"
  ),
  panelPlaceholder(
    "addMorePlaceholder",
    "held mobile modal input",
    "heldMobile"
  ),
  panelPlaceholder("searchPlaceholder", "single button panel", "button"),
  panelPlaceholder("searchPlaceholder", "multiple button panel", "multiButton"),
  panelPlaceholder(
    "searchPlaceholder",
    "multiple button chip panel",
    "heldButton"
  ),
  panelPlaceholder("searchPlaceholder", "single mobile modal", "mobile"),
  attr(
    "searchPlaceholder",
    "persistent list input",
    "list",
    ".d-select__filter",
    "placeholder"
  ),
  drawn("noResults", "empty state", "input", ".d-select__empty", {
    action: "empty",
    keepEmpty: true,
  }),
  spoken("noResults", "empty announcement", "input", { action: "empty" }),
  attr("ariaLabel", "desktop input", "input", ".d-select__input", "aria-label"),
  attr(
    "ariaLabel",
    "button trigger",
    "button",
    ".d-select__trigger",
    "aria-label"
  ),
  attr(
    "ariaLabel",
    "static trigger",
    "static",
    ".d-select__trigger",
    "aria-label"
  ),
  attr(
    "ariaLabel",
    "mobile trigger",
    "mobile",
    ".d-select__trigger",
    "aria-label"
  ),
  attr(
    "ariaLabel",
    "windowed listbox",
    "input",
    "[role='listbox']",
    "aria-label",
    { open: true }
  ),
  attr(
    "ariaLabel",
    "static listbox",
    "static",
    "[role='listbox']",
    "aria-label",
    { open: true }
  ),
  attr(
    "ariaLabel",
    "button panel input",
    "button",
    ".d-select__filter",
    "aria-label",
    { open: true }
  ),
  attr("ariaLabel", "mobile modal", "mobile", "[role='dialog']", "aria-label", {
    open: true,
  }),
  attr(
    "ariaLabel",
    "mobile modal input",
    "mobile",
    ".d-select__filter",
    "aria-label",
    { open: true }
  ),
  attr(
    "ariaLabel",
    "persistent list input",
    "list",
    ".d-select__filter",
    "aria-label"
  ),
  attr(
    "ariaLabel",
    "persistent listbox",
    "list",
    "[role='listbox']",
    "aria-label"
  ),
  attr(
    "labelWithValue",
    "button value name",
    "valueButton",
    ".d-select__trigger",
    "aria-label"
  ),
  attr(
    "labelWithValue",
    "disabled static value name",
    "valueStaticDisabled",
    ".d-select__trigger",
    "aria-label"
  ),
  attr(
    "labelWithValue",
    "mobile value name",
    "valueMobile",
    ".d-select__trigger",
    "aria-label"
  ),
  attr(
    "labelWithCount",
    "compact input name",
    "compact",
    ".d-select__input",
    "aria-label"
  ),
  attr(
    "labelWithCount",
    "button count name",
    "countButton",
    ".d-select__trigger",
    "aria-label"
  ),
  attr(
    "labelWithCount",
    "mobile count name",
    "countMobile",
    ".d-select__trigger",
    "aria-label"
  ),
  attr(
    "footerLabel",
    "footer group",
    "footer",
    ".d-select__footer",
    "aria-label",
    { open: true }
  ),
  attr(
    "clear",
    "single clear button",
    "clear",
    ".d-select__clear",
    "aria-label"
  ),
  attr(
    "clearAll",
    "multiple clear button",
    "clearAll",
    ".d-select__clear",
    "aria-label"
  ),
  spoken("selectionCleared", "single clear announcement", "clear", {
    action: "clear",
  }),
  spoken("selectionCleared", "multiple clear announcement", "clearAll", {
    action: "clear",
  }),
  drawn("minChars", "typing hint", "minChars", ".d-select__min-chars", {
    open: true,
  }),
  spoken("minChars", "typing announcement", "minChars", { open: true }),
  drawn("maximum", "limit line", "maximum", ".d-select__limit", {
    open: true,
    limit: true,
  }),
  spoken("maximum", "limit announcement", "maximum", { open: true }),
  drawn("minimum", "limit line", "minimum", ".d-select__limit", {
    open: true,
    limit: true,
  }),
  spoken("minimum", "limit announcement", "minimum", { open: true }),
  drawn(
    "removeHint",
    "desktop chip hint",
    "held",
    ".d-select__chip-remove .sr-only"
  ),
  drawn(
    "removeHint",
    "selection strip hint",
    "compact",
    ".d-select__strip-remove .sr-only",
    { open: true }
  ),
  attr(
    "chipsLabel",
    "trigger chip group",
    "held",
    ".d-select__trigger .d-select__chip-list",
    "aria-label"
  ),
  attr(
    "chipsLabel",
    "modal chip group",
    "heldMobile",
    ".d-select__panel .d-select__chip-list",
    "aria-label",
    { open: true }
  ),
  attr(
    "chipsLabel",
    "persistent chip group",
    "heldList",
    ".d-select__chip-list",
    "aria-label"
  ),
  attr(
    "stripLabel",
    "selection strip",
    "compact",
    ".d-select__strip",
    "aria-label",
    { open: true }
  ),
  attr(
    "removeSelected",
    "touch chip remove button",
    "held",
    ".d-select__chip-remove",
    "aria-label",
    { touch: true }
  ),
  attr(
    "removeSelected",
    "touch strip remove button",
    "heldCompact",
    ".d-select__strip-remove",
    "aria-label",
    { touch: true, open: true }
  ),
  drawn(
    "chipsHint",
    "interactive input hint",
    "held",
    ".d-select__chips > .sr-only[id^='d-select-chip-hint-']",
    { hint: true }
  ),
  drawn(
    "chipsHint",
    "modal input hint",
    "heldMobile",
    ".d-select__panel .d-select__chips > .sr-only[id^='d-select-chip-hint-']",
    { hint: true, open: true }
  ),
  drawn(
    "chipsHint",
    "persistent input hint",
    "heldList",
    ".d-select__chips > .sr-only[id^='d-select-chip-hint-']",
    { hint: true }
  ),
  drawn(
    "selectedOptionsHint",
    "display-only input hint",
    "compact",
    ".d-select__chips > .sr-only[id^='d-select-chip-hint-']",
    { hint: true }
  ),
  drawn(
    "selectedCount",
    "trigger summary",
    "heldButton",
    ".d-select__chips-summary",
    { open: true }
  ),
  drawn(
    "selectedCount",
    "caption count name",
    "captionCount",
    "span[id$='-labelled-value']",
    { labelledValue: true }
  ),
  spoken("updatingSelection", "pending update announcement", "update"),
  spoken("optionSelected", "programmatic selection announcement", "select"),
  spoken("optionAdded", "addition announcement", "held", { action: "add" }),
  spoken("optionsAdded", "bulk addition", "bulk"),
  spoken("optionsNotAddedHeld", "bulk held part", "bulk"),
  spoken("optionsNotAddedLimit", "bulk limit part", "bulk"),
  spoken("bulkAddSummary", "bulk composed announcement", "bulk"),
  spoken("allAlreadySelected", "held-only bulk announcement", "already"),
  spoken("optionRemoved", "chip removal announcement", "held", {
    action: "remove",
  }),
  spoken("optionsRemoved", "partial clear announcement", "partialClear", {
    action: "clear",
  }),
  drawn(
    "lockedHint",
    "locked chip hint",
    "locked",
    ".d-select__chip.--locked .d-select__chip-remove .sr-only"
  ),
  drawn(
    "lockedHint",
    "locked strip hint",
    "lockedCompact",
    ".d-select__strip-item.--locked .d-select__strip-remove .sr-only",
    { open: true }
  ),
  drawn(
    "lockedHint",
    "locked row description",
    "locked",
    ".d-select__option.--locked .d-select__option-locked-hint",
    { open: true }
  ),
  drawn("loadError", "error message", "error", ".d-select__error-message", {
    open: true,
  }),
  drawn("retry", "retry button", "error", ".d-select__retry", { open: true }),
  attr(
    "unresolvedValue",
    "unresolved input value",
    "unresolvedInput",
    ".d-select__input",
    "value",
    { property: true }
  ),
  drawn(
    "unresolvedValue",
    "unresolved chip label",
    "unresolvedChip",
    ".d-select__chip .d-select__unresolved"
  ),
  drawn(
    "unresolvedValue",
    "unresolved strip label",
    "unresolvedStrip",
    ".d-select__strip .d-select__unresolved",
    { open: true }
  ),
  spoken("resultsCount", "known result count", "resultsCount", { open: true }),
  spoken("resultsLoaded", "partial result count", "resultsLoaded", {
    open: true,
  }),
  spoken("filteredResults", "filtered multi-select count", "filteredMulti", {
    open: true,
    action: "narrow",
  }),
  spoken(
    "filteredResultsAll",
    "unfiltered multi-select count",
    "filteredOpen",
    { open: true }
  ),
  spoken(
    "selectedOfResults",
    "selected part of a multi-select count",
    "filteredOpen",
    { open: true }
  ),
  spoken(
    "noneOfResultsSelected",
    "selected part with nothing selected",
    "filteredNone",
    { open: true }
  ),
  drawn("maxLoaded", "narrowing hint", "maxLoaded", ".d-select__narrow", {
    open: true,
  }),
  spoken("maxLoaded", "narrowing announcement", "maxLoaded", { open: true }),
  spoken("stillLoading", "pending Enter announcement", "stillLoading"),
  spoken("loadingMore", "page loading announcement", "reveal"),
  spoken("loadingComplete", "page completion announcement", "reveal"),
  drawn("typeHint", "above the options", "create", ".d-select__type-hint", {
    open: true,
  }),
  spoken("typeHint", "typing hint announcement", "create", { open: true }),
  drawn("typeHint", "empty list", "createEmpty", ".d-select__empty", {
    open: true,
    emptyFallback: () => i18n("d_select.no_results"),
  }),
  drawn("createOption", "create row", "create", "[role='option'].--create", {
    action: "create",
  }),
  drawn("compactCount", "bare chip count", "compact", ".d-select__chips-more"),
  drawn("moreChips", "overflow badge", "overflow", ".d-select__chips-more"),
  drawn("noneLabel", "none row", "none", "[role='option'][data-value='']", {
    open: true,
  }),
  drawn(
    "loadingLabel",
    "loading status",
    "loading",
    ".d-select__loading-status"
  ),
  drawn(
    "loadingLabel",
    "persistent list loading status",
    "loadingList",
    ".d-select__loading-status"
  ),
];

/**
 * Drives one public use, including held requests whose assertions must run before settledness.
 * `failed` stops a wait for loading feedback that an expected assertion keeps from rendering.
 */
/**
 * Rows that mount, open and act on the select the same way, so one render can check them all.
 * A reveal row is observed at a moment its key decides, so it keeps a render of its own, and so
 * does a row in a scenario whose texts replace or compose one another.
 */
const SEPARATE_ROWS = new Set(["bulk", "button", "filteredOpen", "reveal"]);

const USE_GROUPS = (() => {
  const groups = new Map();
  for (const row of USES) {
    const signature = JSON.stringify([
      row.scenario,
      Boolean(row.open),
      row.action ?? null,
      Boolean(row.touch),
      SEPARATE_ROWS.has(row.scenario) ? row.key : null,
    ]);
    if (!groups.has(signature)) {
      groups.set(signature, []);
    }
    groups.get(signature).push(row);
  }
  return [...groups.values()];
})();

/** Names a group of rows by how its select is driven. */
function driveLabel(row) {
  const parts = [row.scenario];
  if (row.open) {
    parts.push("open");
  }
  if (row.action) {
    parts.push(`after ${row.action}`);
  }
  if (row.touch) {
    parts.push("on touch");
  }
  if (SEPARATE_ROWS.has(row.scenario)) {
    parts.push(row.key);
  }
  return parts.join(", ");
}

/** Makes the capabilities report touch when any row in the render needs it. */
function stubTouch(owner, rows) {
  if (rows.some((row) => row.touch)) {
    sinon.stub(owner.lookup("service:capabilities"), "touch").get(() => true);
  }
}

async function drive(row, configuration, observe, failed = () => false) {
  const loadingShown = () =>
    waitUntil(() => failed() || find(".d-select__skeleton"));

  if (row.scenario === "loadingList") {
    const pending = gate();
    const mounting = mount({
      ...configuration,
      list: true,
      load: () => pending.promise,
      loadingStatus: true,
    });
    try {
      await loadingShown();
      await observe();
    } finally {
      pending.resolve(ITEMS);
      await mounting;
    }
    return;
  }
  if (["loading", "stillLoading"].includes(row.scenario)) {
    const pending = gate();
    await mount({
      ...configuration,
      load: () => pending.promise,
      loadingStatus: row.scenario === "loading",
    });
    const opening = click(".d-select__trigger");
    try {
      await loadingShown();
      if (row.scenario === "stillLoading") {
        press("Enter");
      }
      await rerender();
      await observe();
    } finally {
      pending.resolve(ITEMS);
      await opening;
    }
    return;
  }
  if (row.scenario === "reveal") {
    enableVirtualization();
    const pending = gate();
    const requested = tracked(false);
    const initial = Array.from({ length: 40 }, (_, index) => ({
      id: index + 1,
      name: `Fruit ${index + 1}`,
    }));
    const load = (_query, { offset = 0 }) => {
      if (offset === 0) {
        return Promise.resolve({ options: initial, total: 41 });
      }
      requested.value = true;
      return pending.promise;
    };
    await mount({ ...configuration, load, scrolling: true });
    await click(".d-select__trigger");
    try {
      const viewport = find(".d-virtual-list");
      viewport.scrollTop = viewport.scrollHeight;
      viewport.dispatchEvent(new Event("scroll"));
      await waitUntil(() => requested.value);
      await waitFor(".d-select__skeleton");
      await rerender();
      if (row.key === "loadingMore") {
        await observe();
      }
    } finally {
      pending.resolve({ options: [{ id: 41, name: "Last fruit" }], total: 41 });
      await settled();
    }
    if (row.key === "loadingComplete") {
      await observe();
    }
    return;
  }
  if (["update", "select", "bulk", "already"].includes(row.scenario)) {
    const pending = gate();
    const onSelect = (control) => {
      if (row.scenario === "update") {
        return control.update(() => pending.promise);
      }
      if (row.scenario === "select") {
        return control.select(ITEMS[1]);
      }
      return control.selectMany(
        row.scenario === "already" ? [ITEMS[0]] : ITEMS
      );
    };
    const multiple = ["bulk", "already"].includes(row.scenario);
    await mount({
      ...configuration,
      options: [
        ...ITEMS,
        selectOption({ id: "run-action", name: "Run action" }, { onSelect }),
      ],
      multiple,
      value: multiple ? [1] : null,
      maximum: row.scenario === "bulk" ? 2 : undefined,
    });
    await click(".d-select__trigger");
    const choosing = click(optionWithText("Run action"));
    try {
      if (row.scenario === "update") {
        await waitFor(".d-select__pending-icon");
        // Drain the feedback timer without waiting for the held update's test waiter.
        await waitUntil(() => {
          const { hasPendingTimers, hasRunLoop, isRenderPending } =
            getSettledState();
          return !hasPendingTimers && !hasRunLoop && !isRenderPending;
        });
      } else {
        await choosing;
      }
      await observe();
    } finally {
      pending.resolve();
      await choosing;
    }
    return;
  }
  const state = await mount({ ...SCENARIOS[row.scenario], ...configuration });
  if (row.open || ["empty", "add", "create"].includes(row.action)) {
    await click(".d-select__trigger");
  }
  if (row.action === "empty" || row.action === "create") {
    await fillIn("input[role='combobox']", "Pear");
  } else if (row.action === "narrow") {
    await fillIn("input[role='combobox']", "an");
  } else if (row.action === "clear") {
    await click(".d-select__clear");
  } else if (row.action === "add") {
    await click(optionWithText("Banana"));
  } else if (row.action === "remove") {
    await click(".d-select__chip-remove");
  }
  await observe(state);
}

function assertUse(assert, row, expected, announce) {
  if (row.description) {
    const ids =
      find(row.selector)
        .getAttribute("aria-describedby")
        ?.split(/\s+/)
        .filter(Boolean) ?? [];
    if (expected === "") {
      assert
        .dom(row.selector)
        .doesNotHaveAttribute(
          "placeholder",
          "the empty placeholder has no attribute"
        );
      assert.true(
        ids.includes("texts-description"),
        "the consumer's description stays"
      );
      for (const id of ids) {
        const element = document.getElementById(id);
        assert.notStrictEqual(
          element?.textContent.trim(),
          "",
          "no empty placeholder description remains"
        );
        const retainedDescription =
          id === "texts-description" || id.startsWith("d-select-chip-hint-");
        assert.true(
          retainedDescription,
          "only the consumer and chip hint remain"
        );
      }
    } else {
      const element = document.getElementById(ids[0]);
      assert
        .dom(element)
        .hasText(
          expected,
          "the first description contains the customized placeholder"
        )
        .hasClass("sr-only", "the duplicate text is visually hidden");
    }
    return;
  }
  if (row.announcement) {
    const messages = announce.getCalls().map((call) => call.args[0]);
    if (expected === "") {
      assert.false(
        messages.some((message) => message.trim() === ""),
        "empty text never reaches a11y.announce"
      );
      const original = {
        noResults: i18n("d_select.no_results_for", { query: "Pear" }),
        selectionCleared: i18n("d_select.selection_cleared"),
        minChars: i18n("d_select.min_chars", { count: 3 }),
        maximum: i18n("d_select.maximum", { count: 2 }),
        minimum: i18n("d_select.minimum", { count: 3, selected: 1 }),
        updatingSelection: i18n("d_select.updating_selection"),
        optionSelected: i18n("d_select.option_selected", { item: "Banana" }),
        optionAdded: i18n("d_select.option_added", { item: "Banana" }),
        optionsAdded: i18n("d_select.options_added", { count: 1 }),
        optionsNotAddedHeld: i18n("d_select.options_not_added_held", {
          count: 1,
        }),
        optionsNotAddedLimit: i18n("d_select.options_not_added_limit", {
          count: 1,
        }),
        allAlreadySelected: i18n("d_select.all_already_selected"),
        optionRemoved: i18n("d_select.option_removed", { item: "Apple" }),
        optionsRemoved: i18n("d_select.options_removed", { count: 2 }),
        resultsCount: i18n("d_select.results_count", { count: 3 }),
        resultsLoaded: i18n("d_select.results_loaded", { count: 3 }),
        filteredResults: i18n("d_select.filtered_results", {
          results: i18n("d_select.results_count", { count: 1 }),
          query: "an",
          selected: i18n("d_select.selected_of_results", { count: 1 }),
        }),
        filteredResultsAll: i18n("d_select.filtered_results_all", {
          results: i18n("d_select.results_count", { count: 3 }),
          selected: i18n("d_select.selected_of_results", { count: 1 }),
        }),
        selectedOfResults: i18n("d_select.selected_of_results", {
          count: 1,
        }),
        noneOfResultsSelected: i18n("d_select.none_of_results_selected"),
        maxLoaded: i18n("d_select.max_loaded"),
        typeHint: i18n("d_select.search_or_add"),
        stillLoading: i18n("d_select.still_loading"),
        loadingMore: i18n("d_select.loading_more"),
        loadingComplete: i18n("d_select.loading_complete"),
      }[row.key];
      if (original) {
        assert.false(
          messages.some((message) => message.includes(original)),
          "suppressed text does not fall back to the default announcement"
        );
      }
      const bulkParts = {
        optionsAdded: i18n("d_select.options_added", { count: 1 }),
        optionsNotAddedHeld: i18n("d_select.options_not_added_held", {
          count: 1,
        }),
        optionsNotAddedLimit: i18n("d_select.options_not_added_limit", {
          count: 1,
        }),
      };
      if (Object.hasOwn(bulkParts, row.key)) {
        for (const [key, part] of Object.entries(bulkParts)) {
          if (key !== row.key) {
            assert.true(
              messages.some((message) => message.includes(part)),
              `${key} still contributes when another bulk part is empty`
            );
          }
        }
      }
      if (row.key === "bulkAddSummary") {
        const parts = [
          i18n("d_select.options_added", { count: 1 }),
          i18n("d_select.options_not_added_held", { count: 1 }),
          i18n("d_select.options_not_added_limit", { count: 1 }),
        ];
        assert.false(
          messages.some((message) =>
            parts.some((part) => message.includes(part))
          ),
          "an empty summary does not announce its unsuppressed parts"
        );
      }
    } else {
      assert.true(
        announce
          .getCalls()
          .some(
            (call) =>
              call.args[0].includes(expected) && call.args[1] === "polite"
          ),
        `${row.place} speaks the customized text politely`
      );
    }
    return;
  }
  if (expected !== "") {
    if (row.property) {
      assert
        .dom(row.selector)
        .hasValue(
          expected,
          "the customized unresolved label is the input value"
        );
    } else if (row.attribute) {
      assert
        .dom(row.selector)
        .hasAttribute(
          row.attribute,
          expected,
          `${row.place} carries the customized attribute`
        );
    } else {
      assert
        .dom(row.selector)
        .hasText(expected, `${row.place} draws the customized text`);
    }
    if (row.hint) {
      const hint = find(row.selector);
      assert.true(
        findAll("input[aria-describedby]").some((input) =>
          input.getAttribute("aria-describedby").split(/\s+/).includes(hint.id)
        ),
        "the input references its non-empty hint"
      );
    }
  } else if (row.emptyFallback) {
    assert
      .dom(row.selector)
      .hasText(row.emptyFallback(), "it falls back to the empty state's text");
  } else if (row.keepEmpty) {
    assert
      .dom(row.selector)
      .exists("the no-results bookkeeping element stays")
      .hasText("", "it has no text")
      .doesNotHaveAttribute(
        "role",
        "the empty bookkeeping element has no role"
      );
  } else if (row.attribute) {
    assert
      .dom(row.selector)
      .exists("the input still exists")
      .doesNotHaveAttribute(row.attribute, "the empty attribute is omitted");
  } else {
    assert.dom(row.selector).doesNotExist("the empty text leaves no element");
  }
  if (expected === "" && (row.limit || row.hint || row.labelledValue)) {
    for (const node of findAll("[aria-describedby], [aria-labelledby]")) {
      for (const attribute of ["aria-describedby", "aria-labelledby"]) {
        const ids =
          node.getAttribute(attribute)?.split(/\s+/).filter(Boolean) ?? [];
        assert.true(
          ids.every((id) => document.getElementById(id)),
          `${attribute} has no dangling id after suppression`
        );
      }
    }
  }
  if (expected === "" && (row.limit || row.key === "maxLoaded")) {
    assert
      .dom("[role='option']")
      .exists(
        { count: ITEMS.length },
        "suppressing a panel message leaves the item rows intact"
      );
  }
}

function assertValues(assert, row, calls) {
  assert.true(calls.called, "the engine evaluated the supplied text function");
  const context = calls.lastCall?.args[1];
  const multiple = Boolean(
    SCENARIOS[row.scenario]?.multiple ||
    SCENARIOS[row.scenario]?.list ||
    ["bulk", "already", "loadingList"].includes(row.scenario)
  );
  assert.strictEqual(
    context?.kind,
    "texts-kind",
    "the context includes the kind"
  );
  assert.strictEqual(
    context?.identifier,
    "texts-test",
    "the context includes the identifier"
  );
  assert.strictEqual(
    context?.multiple,
    multiple,
    "the context describes the actual selection mode"
  );
  assert.strictEqual(
    typeof context?.text,
    "function",
    "the context includes the text accessor"
  );
  const values = calls.lastCall?.args[0];
  if (row.key === "addMorePlaceholder") {
    assert.strictEqual(
      values?.selected,
      row.scenario === "compact" ? 2 : 1,
      "selected is the held count"
    );
    assert.false(
      Object.hasOwn(values ?? {}, "maximum"),
      "uncapped prompts omit maximum"
    );
    return;
  }
  if (row.key === "bulkAddSummary") {
    assert.strictEqual(
      typeof values?.added,
      "string",
      "added is the previously composed text"
    );
    assert.strictEqual(
      values?.not_added,
      i18n("d_select.options_not_added_limit", { count: 1 }),
      "the last summary receives the translated limit part"
    );
    assert.deepEqual(
      Object.keys(values ?? {}).sort(),
      ["added", "not_added"],
      "the summary uses the documented placeholder names"
    );
    return;
  }
  const expected =
    {
      labelWithValue: { label: i18n("d_select.aria_label"), value: "Apple" },
      labelWithCount: { label: i18n("d_select.aria_label"), count: 2 },
      minChars: { count: 3 },
      maximum: { count: 2 },
      minimum: { count: 3, selected: 1 },
      removeSelected: { item: "Apple" },
      selectedCount: { count: row.scenario === "captionCount" ? 2 : 1 },
      optionSelected: { item: "Banana" },
      optionAdded: { item: "Banana" },
      optionsAdded: { count: 1 },
      optionsNotAddedHeld: { count: 1 },
      optionsNotAddedLimit: { count: 1 },
      optionRemoved: { item: "Apple" },
      optionsRemoved: { count: 2 },
      lockedHint: { item: "Apple" },
      chipsHint: { rtl: false },
      unresolvedValue: { value: "404" },
      resultsCount: { count: 3 },
      resultsLoaded: { count: 3 },
      filteredResults: {
        results: i18n("d_select.results_count", { count: 1 }),
        query: "an",
        selected: i18n("d_select.selected_of_results", { count: 1 }),
      },
      filteredResultsAll: {
        results: i18n("d_select.results_count", { count: 3 }),
        selected: i18n("d_select.selected_of_results", { count: 1 }),
      },
      selectedOfResults: { count: 1 },
      noResults: { query: "Pear" },
      typeHint: { creates: true, listed: row.scenario === "create" },
      createOption: { label: "Pear" },
      compactCount: { count: 2 },
      moreChips: { count: 2 },
    }[row.key] ?? {};
  assert.deepEqual(
    values,
    expected,
    `${row.key} receives the documented values`
  );
}

function assertPlaceholderDescription(assert, selector, description) {
  const ids =
    find(selector)
      .getAttribute("aria-describedby")
      ?.split(/\s+/)
      .filter(Boolean) ?? [];
  if (description === "none") {
    assert.deepEqual(
      ids,
      [],
      "without another description no placeholder id is added"
    );
    assert.false(
      findAll(".sr-only").some(
        (element) => element.textContent.trim() === "Empty prompt"
      ),
      "there is no redundant hidden placeholder"
    );
    return ids;
  }
  assert.true(
    ids.length >= 2,
    "the input has the placeholder and the existing description"
  );
  const first = document.getElementById(ids[0]);
  assert
    .dom(first)
    .hasClass("sr-only", "the first description is visually hidden")
    .hasText(
      description === "chips" ? "Held prompt" : "Empty prompt",
      "the first description repeats the actual input placeholder"
    );
  assert.strictEqual(
    findAll(".sr-only").filter(
      (element) => element.textContent.trim() === first?.textContent.trim()
    ).length,
    1,
    "the placeholder description is rendered once"
  );
  if (description === "consumer") {
    assert.strictEqual(
      ids[1],
      "texts-description",
      "the consumer id follows the placeholder id"
    );
  } else {
    assert
      .dom(document.getElementById(ids[1]))
      .hasText(
        i18n("d_select.chips_hint"),
        "the interactive chip hint follows the placeholder"
      );
  }
  return ids;
}

function assertDescriptionRemoved(assert, selector, ids) {
  assert
    .dom(selector)
    .doesNotHaveAttribute(
      "placeholder",
      "empty removes the placeholder attribute"
    );
  assert.strictEqual(
    document.getElementById(ids[0]),
    null,
    "empty removes its hidden description"
  );
  assert.deepEqual(
    find(selector).getAttribute("aria-describedby").split(/\s+/),
    ids.slice(1),
    "empty removes only the placeholder reference"
  );
}

module("Integration | ui-kit | select | texts", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.warnings = sinon.spy();
    warningSink.value = this.warnings;
    this.announce = sinon.spy(this.owner.lookup("service:a11y"), "announce");
  });

  hooks.afterEach(function () {
    warningSink.value = undefined;
    resetOnerror();
    disableVirtualization();
  });

  module("layering", function () {
    test("kindTexts keys are fixed at construction while declared values remain live", async function (assert) {
      const config = captureConfig();
      const state = await mount({ kindTexts: { recipePrompt: "first" } });
      await click(".d-select__trigger");
      assert.strictEqual(
        renderSelectText(config.value, "recipePrompt"),
        "first",
        "the initial recipe key is declared"
      );
      state.value = {
        ...state.value,
        kindTexts: { recipePrompt: "second", latePrompt: "late" },
      };
      await settled();
      assert.strictEqual(
        renderSelectText(config.value, "recipePrompt"),
        "second",
        "a declared key's value remains live"
      );
      assert.false(
        Object.hasOwn(config.value.texts, "latePrompt"),
        "a later recipe key is not admitted into the schema"
      );

      await expectAssertion(
        assert,
        async () => {
          state.value = { ...state.value, texts: { latePrompt: "caller" } };
          await settled();
        },
        /unknown text "latePrompt"/
      );
    });

    test("kindTexts takes a list of layers, each above the one before, for nested recipes", async function (assert) {
      const config = captureConfig();
      await mount({
        kindTexts: [
          {
            placeholder: "inner",
            innerText: "inner text",
            shared: "inner",
            deferred: "inner kept",
          },
          {
            placeholder: (_values, context) =>
              `outer(${context.text("placeholder")})`,
            outerText: "outer text",
            shared: "outer",
            deferred: () => undefined,
          },
        ],
      });

      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          "outer(inner)",
          "the outer layer's own key reads the inner layer"
        );
      await click(".d-select__trigger");
      assert.deepEqual(
        ["innerText", "outerText", "shared"].map((key) =>
          renderSelectText(config.value, key)
        ),
        ["inner text", "outer text", "outer"],
        "every layer declares its keys, and the outer one wins"
      );
      assert.strictEqual(
        renderSelectText(config.value, "deferred"),
        "inner kept",
        "an outer function returning undefined hands back to the inner layer"
      );
    });

    test("kindTextWrappers keys are fixed at construction", async function (assert) {
      const config = captureConfig();
      const state = await mount({
        kindTexts: { recipeText: "recipe", sibling: "sibling" },
        wrappers: { recipeText: (final) => `first(${final})` },
      });
      await click(".d-select__trigger");
      assert.strictEqual(
        renderSelectText(config.value, "recipeText"),
        "first(recipe)",
        "the initial wrapper applies"
      );
      state.value = {
        ...state.value,
        wrappers: {
          recipeText: (final) => `second(${final})`,
          sibling: () => "late wrapper",
        },
      };
      await settled();
      assert.strictEqual(
        renderSelectText(config.value, "recipeText"),
        "second(recipe)",
        "a declared wrapper's value remains live"
      );
      assert.strictEqual(
        renderSelectText(config.value, "sibling"),
        "sibling",
        "adding a new wrapper key later has no effect"
      );
    });

    test("DSelectList forwards kind texts and wrappers across all option layers", async function (assert) {
      customizeSelects((selects) => {
        selects.forAll((spec) =>
          spec.config(() => ({ texts: { searchPlaceholder: "all" } }))
        );
        selects.forKind("texts-kind", (spec) =>
          spec.config(() => ({ texts: { searchPlaceholder: "kind" } }))
        );
        selects.forIdentifier("texts-test", (spec) =>
          spec.config(() => ({ texts: { searchPlaceholder: "identifier" } }))
        );
      });
      await mount({
        list: true,
        value: [1],
        kindTexts: { searchPlaceholder: "recipe" },
        texts: { searchPlaceholder: "caller", chipsHint: "Caller chip hint" },
        wrappers: { searchPlaceholder: (final) => `wrapped ${final}` },
      });
      assert
        .dom(".d-select__filter")
        .hasAttribute(
          "placeholder",
          "wrapped identifier",
          "the list wraps the final customization layer"
        );
      assert
        .dom(".d-select__chips > .sr-only[id^='d-select-chip-hint-']")
        .hasText(
          "Caller chip hint",
          "a call-site sibling survives the higher layers"
        );
    });

    test("each of the six layers wins over all lower layers", async function (assert) {
      const tier = tracked(0);
      customizeSelects((selects) => {
        selects.forIdentifier("texts-test", (spec) =>
          spec.config(() =>
            tier.value >= 5 ? { texts: { placeholder: "identifier" } } : {}
          )
        );
        selects.forKind("texts-kind", (spec) =>
          spec.config(() =>
            tier.value >= 4
              ? { texts: { placeholder: "kind customization" } }
              : {}
          )
        );
        selects.forAll((spec) =>
          spec.config(() =>
            tier.value >= 3
              ? { texts: { placeholder: "all customization" } }
              : {}
          )
        );
      });
      const state = await mount({ kindTexts: { placeholder: null } });
      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          i18n("d_select.placeholder"),
          "the engine default is the lowest layer"
        );
      state.value = { ...state.value, kindTexts: { placeholder: "recipe" } };
      await settled();
      assert
        .dom(".d-select__input")
        .hasAttribute("placeholder", "recipe", "the recipe beats the engine");
      state.value = { ...state.value, texts: { placeholder: "call site" } };
      await settled();
      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          "call site",
          "the call site beats the recipe"
        );
      for (const [level, expected] of [
        [3, "all customization"],
        [4, "kind customization"],
        [5, "identifier"],
      ]) {
        tier.value = level;
        await settled();
        assert
          .dom(".d-select__input")
          .hasAttribute(
            "placeholder",
            expected,
            `${expected} beats lower tiers even when registered first`
          );
      }
    });

    test("per-entry merging preserves siblings from every layer", async function (assert) {
      const snapshot = tracked(undefined);
      customizeSelects((selects) => {
        selects.forAll((spec) =>
          spec.config(() => ({
            texts: { placeholder: "all", noResults: "all sibling" },
          }))
        );
        selects.forKind("texts-kind", (spec) =>
          spec.config(() => ({
            texts: { placeholder: "kind", searchPlaceholder: "kind sibling" },
          }))
        );
        selects.forIdentifier("texts-test", (spec) => {
          spec.config(() => ({
            texts: {
              placeholder: "identifier",
              minChars: "identifier sibling",
            },
          }));
          spec.content((items, context) => {
            snapshot.value = context.config;
            return items;
          });
        });
      });
      await mount({
        kindTexts: {
          placeholder: "recipe",
          addMorePlaceholder: "recipe sibling",
        },
        texts: { placeholder: "call", chipsHint: "call sibling" },
      });
      await click(".d-select__trigger");
      for (const [key, expected] of Object.entries({
        placeholder: "identifier",
        addMorePlaceholder: "recipe sibling",
        chipsHint: "call sibling",
        noResults: "all sibling",
        searchPlaceholder: "kind sibling",
        minChars: "identifier sibling",
        clear: i18n("d_select.clear"),
      })) {
        assert.strictEqual(
          renderSelectText(snapshot.value, key),
          expected,
          `${key} survives higher entry overrides`
        );
      }
    });

    test("a snapshot a config step was given keeps rendering the texts of its own steps", async function (assert) {
      let given;
      customizeSelects((selects) => {
        selects.forAll((spec) =>
          spec.config((previous) => {
            given = previous;
            return {};
          })
        );
        selects.forIdentifier("texts-test", (spec) =>
          spec.config(() => ({ texts: { placeholder: "identifier" } }))
        );
      });
      await mount({ texts: { placeholder: "call" } });

      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          "identifier",
          "the select shows the last step's text"
        );
      assert.strictEqual(
        renderSelectText(given, "placeholder"),
        "call",
        "the earlier snapshot never sees a layer added after it"
      );
    });

    test("a text named like an object's built-in member is an ordinary text", async function (assert) {
      let texts;
      customizeSelects((selects) =>
        selects.forAll((spec) =>
          spec.config((previous) => {
            texts = previous.texts;
            return {};
          })
        )
      );
      await mount({
        kindTexts: {
          ["__proto__"]: "Recipe prompt",
          toString: null,
          placeholder: (_values, context) =>
            `${context.text("__proto__")}|${context.text("toString")}`,
        },
      });

      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          "Recipe prompt|",
          "the recipe's own entry is kept, and an unset one inherits nothing"
        );
      assert.strictEqual(
        Object.getOwnPropertyDescriptor(texts, "__proto__")?.value,
        "Recipe prompt",
        "the merged texts a customization reads keep it too"
      );
    });

    for (const tier of ["forAll", "forKind", "forIdentifier"]) {
      test(`registration order within ${tier} is respected`, async function (assert) {
        customizeSelects((selects) => {
          const add = (setup) =>
            tier === "forAll"
              ? selects.forAll(setup)
              : selects[tier](
                  tier === "forKind" ? "texts-kind" : "texts-test",
                  setup
                );
          add((spec) =>
            spec.config(() => ({
              texts: {
                placeholder: "earlier",
                searchPlaceholder: "earlier sibling",
              },
            }))
          );
          add((spec) =>
            spec.config(() => ({ texts: { placeholder: "later" } }))
          );
        });
        await mount({ variant: "button" });
        assert
          .dom(".d-select__placeholder")
          .hasText("later", "the later registration wins");
        await click(".d-select__trigger");
        assert
          .dom(".d-select__filter")
          .hasAttribute(
            "placeholder",
            "earlier sibling",
            "an earlier sibling is retained"
          );
      });
    }

    test("nullish entries at every higher tier are no-ops", async function (assert) {
      customizeSelects((selects) => {
        selects.forAll((spec) =>
          spec.config(() => ({
            texts: { placeholder: null, searchPlaceholder: undefined },
          }))
        );
        selects.forKind("texts-kind", (spec) =>
          spec.config(() => ({
            texts: { placeholder: undefined, searchPlaceholder: null },
          }))
        );
        selects.forIdentifier("texts-test", (spec) =>
          spec.config(() => ({
            texts: {
              placeholder: () => null,
              searchPlaceholder: () => undefined,
            },
          }))
        );
      });
      await mount({
        variant: "button",
        kindTexts: {
          placeholder: "recipe prompt",
          searchPlaceholder: "recipe search",
        },
        texts: { placeholder: null, searchPlaceholder: undefined },
      });
      assert
        .dom(".d-select__placeholder")
        .hasText(
          "recipe prompt",
          "nullish entries and function results preserve the recipe"
        );
      await click(".d-select__trigger");
      assert
        .dom(".d-select__filter")
        .hasAttribute(
          "placeholder",
          "recipe search",
          "undefined does not erase a sibling"
        );
    });

    test("an empty highest layer omits the place", async function (assert) {
      forIdentifier({ placeholder: "" });
      await mount({
        kindTexts: { placeholder: "recipe" },
        texts: { placeholder: "call" },
        variant: "button",
      });
      assert
        .dom(".d-select__placeholder")
        .doesNotExist(
          "an explicit empty entry is not replaced with a lower prompt or empty span"
        );
    });

    test("own-key lookup walks every layer exactly once", async function (assert) {
      const decorate = (layer) => (_values, context) =>
        `${layer}(${context.text("placeholder")})`;
      customizeSelects((selects) => {
        selects.forAll((spec) =>
          spec.config(() => ({ texts: { placeholder: decorate("all") } }))
        );
        selects.forKind("texts-kind", (spec) =>
          spec.config(() => ({ texts: { placeholder: decorate("kind") } }))
        );
        selects.forIdentifier("texts-test", (spec) =>
          spec.config(() => ({
            texts: { placeholder: decorate("identifier") },
          }))
        );
      });
      await mount({
        kindTexts: { placeholder: decorate("recipe") },
        texts: { placeholder: decorate("call") },
      });
      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          `identifier(kind(all(call(recipe(${i18n("d_select.placeholder")})))))`,
          "self lookup descends from the evaluating layer, including to the engine"
        );
    });

    test("a wrapper runs once after the final customization, including empty final", async function (assert) {
      const final = tracked("identifier prompt");
      const config = tracked(undefined);
      const wrap = sinon.spy(
        (text, values, context) =>
          `wrap(${text}/${context.text("recipeText")}/${values.count}/${context.multiple})`
      );
      customizeSelects((selects) =>
        selects.forIdentifier("texts-test", (spec) => {
          spec.config(() => ({ texts: { recipeText: final.value } }));
          spec.content((items, context) => {
            config.value = context.config;
            return items;
          });
        })
      );
      await mount({
        kindTexts: { recipeText: "recipe" },
        texts: { recipeText: "call" },
        wrappers: { recipeText: wrap },
      });
      await click(".d-select__trigger");
      wrap.resetHistory();
      assert.strictEqual(
        renderSelectText(config.value, "recipeText", { count: 4 }),
        "wrap(identifier prompt/identifier prompt/4/false)",
        "wrapper runs above the identifier tier with the values and context"
      );
      assert.strictEqual(
        wrap.callCount,
        1,
        "self lookup does not wrap recursively"
      );
      final.value = "";
      await settled();
      wrap.resetHistory();
      assert.strictEqual(
        renderSelectText(config.value, "recipeText", { count: 4 }),
        "wrap(//4/false)",
        "empty final reaches the wrapper"
      );
      assert.true(wrap.calledOnceWith(""), "empty final wraps once too");
    });

    test("customization snapshots render their own preceding layers without re-entry", async function (assert) {
      const preceding = tracked(undefined);
      customizeSelects((selects) => {
        selects.forAll((spec) =>
          spec.config((current) => {
            preceding.value = current;
            return {
              texts: {
                placeholder: `all(${renderSelectText(current, "placeholder")})`,
              },
            };
          })
        );
        selects.forKind("texts-kind", (spec) =>
          spec.config((current) => ({
            texts: {
              placeholder: `kind(${renderSelectText(current, "placeholder")})`,
            },
          }))
        );
      });
      const state = await mount({ texts: { placeholder: "first" } });
      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          "kind(all(first))",
          "each callback renders the preceding snapshot"
        );
      const old = preceding.value;
      state.value = { ...state.value, texts: { placeholder: "second" } };
      await settled();
      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          "kind(all(second))",
          "the new snapshot uses the changed call site"
        );
      assert.strictEqual(
        renderSelectText(old, "placeholder"),
        "first",
        "a retained snapshot never reads the engine's latest options"
      );
    });

    test("merged texts are copied and frozen without freezing the caller hash", async function (assert) {
      const texts = { placeholder: "caller" };
      const config = captureConfig();
      await mount({ texts });
      await click(".d-select__trigger");
      assert.true(
        Object.isFrozen(config.value),
        "the resolved snapshot is frozen"
      );
      assert.true(
        Object.isFrozen(config.value.texts),
        "its merged texts are frozen"
      );
      assert.false(
        Object.isFrozen(texts),
        "the caller keeps ownership of its hash"
      );
      assert.notStrictEqual(
        config.value.texts,
        texts,
        "the snapshot owns a copy"
      );
      assert.strictEqual(
        config.value.texts.placeholder,
        "caller",
        "callbacks can inspect merged entries"
      );
    });
  });

  module("completeness per use", function () {
    test("every default key has at least one use row", function (assert) {
      const covered = new Set(USES.map((row) => row.key));
      assert.deepEqual(
        [...covered].sort(),
        Object.keys(DEFAULT_SELECT_TEXTS).sort(),
        "the use matrix and exported defaults cover exactly the same keys"
      );
    });

    // Rows driven the same way share one render. Their texts come only through
    // `forIdentifier`: that proves each place reads the merged texts, and the layering
    // tests above prove `@texts` reaches the same layer.
    for (const group of USE_GROUPS) {
      const [first] = group;
      const label = driveLabel(first);

      test(`${label}: every text shown is the customized one`, async function (assert) {
        stubTouch(this.owner, group);
        const spies = {};
        for (const row of group) {
          spies[row.key] ??= sinon.spy(() => `Custom ${row.key}`);
        }
        forIdentifier({ ...spies });
        await drive(first, {}, () => {
          for (const row of group) {
            assertUse(assert, row, `Custom ${row.key}`, this.announce);
            assertValues(assert, row, spies[row.key]);
          }
        });
      });

      const optional = group.filter((row) => !REQUIRED.has(row.key));
      if (optional.length) {
        test(`${label}: an empty text leaves its place out`, async function (assert) {
          stubTouch(this.owner, optional);
          const texts = Object.fromEntries(
            optional.map((row) => [row.key, ""])
          );
          await drive(first, { texts }, () => {
            for (const row of optional) {
              assertUse(assert, row, "", this.announce);
            }
          });
        });
      }

      for (const row of group.filter((r) => REQUIRED.has(r.key))) {
        test(`${row.key}: ${row.place} must not be empty`, async function (assert) {
          stubTouch(this.owner, [row]);
          const configuration = { texts: { [row.key]: "" } };
          await expectAssertion(
            assert,
            (failed) => drive(row, configuration, () => {}, failed),
            new RegExp(row.key)
          );
        });
      }
    }
  });

  module("placeholders", function () {
    test("suppressing the only chip hint also removes the placeholder description", async function (assert) {
      await mount({
        multiple: true,
        value: [1],
        texts: { addMorePlaceholder: "Held prompt", chipsHint: "" },
      });
      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          "Held prompt",
          "the native placeholder remains"
        )
        .doesNotHaveAttribute(
          "aria-describedby",
          "there is no other description to justify a duplicate"
        );
      assert.false(
        findAll(".sr-only").some(
          (element) => element.textContent.trim() === "Held prompt"
        ),
        "no hidden placeholder is rendered without another description"
      );
    });

    for (const mobile of [false, true]) {
      test(`a single ${mobile ? "mobile modal" : "desktop"} input describes its placeholder first`, async function (assert) {
        await mount({
          mobile,
          describedBy: "texts-description",
          texts: {
            placeholder: "Empty prompt",
            searchPlaceholder: "Empty prompt",
          },
        });
        if (mobile) {
          await click(".d-select__trigger");
        }
        assertPlaceholderDescription(
          assert,
          mobile ? ".d-select__filter" : ".d-select__input",
          "consumer"
        );
      });
    }

    test("empty noResults keeps bookkeeping and cancels a queued count", async function (assert) {
      await mount({
        variant: "button",
        texts: { resultsCount: "Queued result count", noResults: "" },
      });
      await click(".d-select__trigger");
      this.announce.resetHistory();
      typeNow("a", ".d-select__filter");
      await rerender();
      typeNow("Pear", ".d-select__filter");
      await settled();
      assert
        .dom(".d-select__empty")
        .exists("the bookkeeping node survives")
        .hasText("", "it has no message")
        .doesNotHaveAttribute("role", "it has no live role");
      assert.false(
        this.announce.calledWith("Queued result count"),
        "the superseded count is cancelled"
      );
      assert.false(
        this.announce.calledWith(""),
        "empty does not clear the a11y queue"
      );
      assert.false(
        this.announce.calledWith(
          i18n("d_select.no_results_for", { query: "Pear" })
        ),
        "the default empty message is not restored"
      );
    });

    test("held desktop inputs default to add_placeholder, including compact inputs", async function (assert) {
      const state = await mount({ multiple: true, value: [1] });
      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          i18n("d_select.add_placeholder"),
          "held values get the default add prompt"
        );
      state.value = { ...state.value, maxVisibleChips: 0 };
      await settled();
      assert
        .dom(".d-select__input")
        .hasAttribute(
          "placeholder",
          i18n("d_select.add_placeholder"),
          "the compact input keeps the add prompt after its count"
        );
    });

    for (const [name, configuration] of [
      ["nothing held", { value: [] }],
      ["at maximum", { value: [1], maximum: 1 }],
      ["disabled", { value: [1], disabled: true }],
    ]) {
      test(`addMorePlaceholder is gated with ${name}`, async function (assert) {
        await mount({
          multiple: true,
          texts: {
            placeholder: "Empty prompt",
            addMorePlaceholder: "Held prompt",
          },
          ...configuration,
        });
        if (name === "nothing held") {
          assert
            .dom(".d-select__input")
            .hasAttribute(
              "placeholder",
              "Empty prompt",
              "empty inputs use placeholder rather than addMorePlaceholder"
            );
        } else {
          assert
            .dom(".d-select__input")
            .doesNotHaveAttribute(
              "placeholder",
              "the held prompt is omitted when another item cannot be added"
            );
        }
      });
    }

    test("a single-select with a value never draws addMorePlaceholder", async function (assert) {
      await mount({ value: 1, texts: { addMorePlaceholder: "Held prompt" } });
      assert
        .dom(".d-select__input")
        .doesNotHaveAttribute(
          "placeholder",
          "single selection does not use a held multi prompt"
        );
    });

    test("addMorePlaceholder values include selected and bounds, omitting an uncapped maximum", async function (assert) {
      const prompt = sinon.spy((values) => `Held ${values.selected}`);
      const state = await mount({
        multiple: true,
        value: [1],
        minimum: 2,
        maximum: 4,
        texts: { addMorePlaceholder: prompt },
      });
      assert.deepEqual(
        prompt.lastCall.args[0],
        { selected: 1, minimum: 2, maximum: 4 },
        "the held prompt gets numeric selection progress and bounds"
      );
      state.value = { ...state.value, maximum: false, value: [1, 2] };
      await settled();
      assert.strictEqual(
        prompt.lastCall.args[0].selected,
        2,
        "selection progress updates"
      );
      assert.false(
        Object.hasOwn(prompt.lastCall.args[0], "maximum"),
        "an uncapped maximum is absent rather than null"
      );
    });

    for (const variant of ["button", "static", "mobile"]) {
      test(`addMorePlaceholder never draws beside chips on a ${variant} trigger`, async function (assert) {
        await mount({
          multiple: true,
          value: [1],
          variant: variant === "mobile" ? undefined : variant,
          mobile: variant === "mobile",
          texts: { addMorePlaceholder: "Held prompt" },
        });
        assert
          .dom(".d-select__trigger .d-select__chip")
          .exists("the trigger shows its held chip");
        assert
          .dom(".d-select__trigger .d-select__placeholder")
          .doesNotExist("there is no prompt span beside it");
        assert
          .dom(".d-select__trigger input[placeholder]")
          .doesNotExist("the trigger has no placeholder input");
      });
    }

    test("the mobile typeahead multi modal follows the empty, held and capped chain", async function (assert) {
      const state = await mount({
        multiple: true,
        mobile: true,
        maximum: 2,
        texts: {
          placeholder: "Empty prompt",
          addMorePlaceholder: "Held prompt",
          searchPlaceholder: "Search fallback",
        },
      });
      await click(".d-select__trigger");
      assert
        .dom(".d-select__filter")
        .hasAttribute(
          "placeholder",
          "Empty prompt",
          "the empty modal uses the same prompt as desktop"
        );
      state.value = { ...state.value, value: [1] };
      await settled();
      assert
        .dom(".d-select__filter")
        .hasAttribute(
          "placeholder",
          "Held prompt",
          "held values switch to the add prompt"
        );
      state.value = { ...state.value, value: [1, 2] };
      await settled();
      assert
        .dom(".d-select__filter")
        .hasAttribute(
          "placeholder",
          "Search fallback",
          "at the cap the modal keeps its search prompt"
        );
      assert
        .dom(".d-select__trigger .d-select__placeholder")
        .doesNotExist("the closed-trigger presentation remains chips");
      state.value = {
        ...state.value,
        value: [1],
        texts: { ...state.value.texts, addMorePlaceholder: "" },
      };
      await settled();
      assert
        .dom(".d-select__filter")
        .doesNotHaveAttribute(
          "placeholder",
          "an intentionally empty held prompt does not fall back to search"
        );
    });

    for (const [name, configuration] of [
      [
        "mobile button multi",
        { mobile: true, multiple: true, variant: "button", value: [1] },
      ],
      ["mobile single", { mobile: true, value: 1 }],
      ["persistent list", { list: true, value: [1] }],
    ]) {
      test(`${name} keeps searchPlaceholder`, async function (assert) {
        await mount({
          ...configuration,
          texts: {
            placeholder: "Empty prompt",
            addMorePlaceholder: "Held prompt",
            searchPlaceholder: "Search prompt",
          },
        });
        if (!configuration.list) {
          await click(".d-select__trigger");
        }
        assert
          .dom(".d-select__filter")
          .hasAttribute(
            "placeholder",
            "Search prompt",
            "this search surface does not use the typeahead multi chain"
          );
      });
    }

    for (const mobile of [false, true]) {
      test(`a pending ${mobile ? "mobile modal" : "desktop"} input suppresses the held prompt`, async function (assert) {
        const pending = gate();
        const action = selectOption(
          { id: "pending-action", name: "Pending action" },
          { onSelect: (control) => control.update(() => pending.promise) }
        );
        await mount({
          multiple: true,
          mobile,
          value: [1],
          options: [...ITEMS, action],
          texts: {
            addMorePlaceholder: "Held prompt",
            searchPlaceholder: "Search fallback",
          },
        });
        await click(".d-select__trigger");
        const choosing = click(optionWithText("Pending action"));
        try {
          await waitFor(".d-select__pending-icon");
          const selector = mobile ? ".d-select__filter" : ".d-select__input";
          if (mobile) {
            assert
              .dom(selector)
              .hasAttribute(
                "placeholder",
                "Search fallback",
                "pending mobile input falls back to the search prompt"
              );
          } else {
            assert
              .dom(selector)
              .doesNotHaveAttribute(
                "placeholder",
                "pending desktop input omits the held prompt"
              );
          }
        } finally {
          pending.resolve();
          await choosing;
        }
      });
    }

    for (const mobile of [false, true]) {
      for (const description of ["none", "consumer", "chips"]) {
        test(`${mobile ? "mobile" : "desktop"} placeholder description with ${description}`, async function (assert) {
          const configuration = {
            multiple: true,
            mobile,
            texts: {
              placeholder: "Empty prompt",
              addMorePlaceholder: "Held prompt",
            },
          };
          if (description === "consumer") {
            configuration.describedBy = "texts-description";
          } else if (description === "chips") {
            configuration.value = [1];
          }
          const state = await mount(configuration);
          if (mobile) {
            await click(".d-select__trigger");
          }
          const selector = mobile ? ".d-select__filter" : ".d-select__input";
          const ids = assertPlaceholderDescription(
            assert,
            selector,
            description
          );
          if (description !== "none") {
            state.value = {
              ...state.value,
              texts: {
                ...state.value.texts,
                placeholder: "",
                addMorePlaceholder: "",
              },
            };
            await settled();
            assertDescriptionRemoved(assert, selector, ids);
          }
        });
      }
    }

    test("minimum receives count and selected for both the line and announcement", async function (assert) {
      const minimum = sinon.spy(
        ({ count, selected }) => `Progress ${selected}/${count}`
      );
      const state = await mount({
        multiple: true,
        minimum: 3,
        value: [1],
        texts: { minimum },
      });
      await click(".d-select__trigger");
      assert
        .dom(".d-select__limit")
        .hasText("Progress 1/3", "the line has selection progress");
      assert.true(
        this.announce.calledWith("Progress 1/3", "polite"),
        "the announcement uses the same progress"
      );
      assert.deepEqual(
        minimum.lastCall.args[0],
        { count: 3, selected: 1 },
        "count means the minimum and selected means held values"
      );
      state.value = { ...state.value, value: [1, 2] };
      await settled();
      assert
        .dom(".d-select__limit")
        .hasText("Progress 2/3", "progress follows external value changes");
      assert.true(
        this.announce.calledWith("Progress 2/3", "polite"),
        "updated progress is announced"
      );
    });
  });

  module("feature switches", function () {
    test("noneOption toggles the none row and its default label", async function (assert) {
      const state = await mount({ value: 1 });
      await click(".d-select__trigger");
      assert
        .dom("[role='option'][data-value='']")
        .doesNotExist("the row is off by default");
      state.value = { ...state.value, noneOption: true };
      await settled();
      assert
        .dom("[role='option'][data-value='']")
        .hasText("None", "the switch enables the contracted default");
      await click("[role='option'][data-value='']");
      assert.strictEqual(state.value.value, null, "the none row selects null");
      state.value = { ...state.value, noneOption: false };
      await settled();
      await click(".d-select__trigger");
      assert
        .dom("[role='option'][data-value='']")
        .doesNotExist("turning the switch off removes the row");
    });

    test("a forAll noneLabel alone never adds a none row", async function (assert) {
      customizeSelects((selects) =>
        selects.forAll((spec) =>
          spec.config(() => ({ texts: { noneLabel: "Global none" } }))
        )
      );
      await mount();
      await click(".d-select__trigger");
      assert
        .dom("[role='option'][data-value='']")
        .doesNotExist("rewording does not enable the feature");
      assert
        .dom("[role='option']")
        .exists({ count: ITEMS.length }, "only real items are drawn");
    });

    test("noneOption is ignored for multiple selection", async function (assert) {
      await mount({
        multiple: true,
        noneOption: true,
        texts: { noneLabel: "No fruit" },
      });
      await click(".d-select__trigger");
      assert
        .dom("[role='option'][data-value='']")
        .doesNotExist("the engine none row remains single-select only");
    });

    test("a customization can enable noneOption and customize its text", async function (assert) {
      customizeSelects((selects) =>
        selects.forIdentifier("texts-test", (spec) =>
          spec.config(() => ({
            noneOption: true,
            texts: { noneLabel: "Customized none" },
          }))
        )
      );
      await mount();
      await click(".d-select__trigger");
      assert
        .dom("[role='option'][data-value='']")
        .hasText(
          "Customized none",
          "the switch and text resolve through options"
        );
    });

    for (const source of ["argument", "customization", "text alone"]) {
      test(`loadingStatus via ${source} controls the status line`, async function (assert) {
        const pending = gate();
        if (source === "customization") {
          customizeSelects((selects) =>
            selects.forIdentifier("texts-test", (spec) =>
              spec.config(() => ({
                loadingStatus: true,
                texts: { loadingLabel: "Customized loading" },
              }))
            )
          );
        }
        await mount({
          load: () => pending.promise,
          loadingStatus: source === "argument",
          texts:
            source === "text alone"
              ? { loadingLabel: "Text without switch" }
              : undefined,
        });
        const opening = click(".d-select__trigger");
        try {
          await waitFor(".d-select__skeleton");
          if (source === "text alone") {
            assert
              .dom(".d-select__loading-status")
              .doesNotExist("a text alone does not enable the line");
          } else {
            assert
              .dom(".d-select__loading-status")
              .hasText(
                source === "argument" ? "Loading…" : "Customized loading",
                "the enabled status uses its resolved text"
              );
          }
        } finally {
          pending.resolve(ITEMS);
          await opening;
        }
        assert
          .dom(".d-select__loading-status")
          .doesNotExist("the status leaves when loading completes");
      });
    }

    test("empty switch labels are allowed while their switches are off", async function (assert) {
      await mount({ texts: { noneLabel: "", loadingLabel: "" } });
      await click(".d-select__trigger");
      assert
        .dom("[role='option'][data-value='']")
        .doesNotExist("empty noneLabel with no noneOption is valid");
      assert
        .dom(".d-select__loading-status")
        .doesNotExist("empty loadingLabel with no loadingStatus is valid");
    });
  });

  module("warnings", function () {
    test("an unknown forAll text warns once across two selects", async function (assert) {
      customizeSelects((selects) =>
        selects.forAll((spec) =>
          spec.config(() => ({ texts: { unknownTypo: "unknown" } }))
        )
      );
      await render(
        <template>
          <DSelect @identifier="first-texts-select" @options={{ITEMS}} />
          <DSelect @identifier="second-texts-select" @options={{ITEMS}} />
        </template>
      );
      assert.strictEqual(
        this.warnings
          .getCalls()
          .filter(
            (call) =>
              call.args[1].id === "discourse.d-select.texts-unknown-key" &&
              call.args[0].includes("unknownTypo")
          ).length,
        1,
        "the unknown key warns once across both selects"
      );
    });

    for (const source of ["@texts", "forKind", "forIdentifier"]) {
      test(`an unknown key in ${source} asserts, listing the known texts`, async function (assert) {
        const texts = { noResultz: "typo" };
        if (source === "forKind") {
          customizeSelects((selects) =>
            selects.forKind("texts-kind", (spec) =>
              spec.config(() => ({ texts }))
            )
          );
        } else if (source === "forIdentifier") {
          forIdentifier(texts);
        }

        await expectAssertion(
          assert,
          () => mount({ texts: source === "@texts" ? texts : undefined }),
          /unknown text "noResultz".*\bnoResults\b/
        );
      });
    }

    test("a forAll key that differs from an engine text only in case asserts", async function (assert) {
      customizeSelects((selects) =>
        selects.forAll((spec) =>
          spec.config(() => ({ texts: { noresults: "typo" } }))
        )
      );

      await expectAssertion(assert, () => mount(), /unknown text "noresults"/);
    });

    for (const [name, entry, id] of [
      [
        "missing translation",
        { translationKey: "d_select.missing_for_texts_test" },
        "discourse.d-select.texts-missing-translation",
      ],
      [
        "translation key supplied as a string",
        "d_select.placeholder",
        "discourse.d-select.texts-translation-key-as-string",
      ],
    ]) {
      test(`a ${name} warns once per select`, async function (assert) {
        const texts = { placeholder: entry };
        const state = tracked(null);
        const onChange = (value) => (state.value = value);
        await render(
          <template>
            <div class="first">
              <DSelect
                @onChange={{onChange}}
                @options={{ITEMS}}
                @texts={{texts}}
                @value={{state.value}}
              />
            </div>
            <div class="second">
              <DSelect @options={{ITEMS}} @texts={{texts}} />
            </div>
          </template>
        );
        await click(".first .d-select__trigger");
        await click(optionWithText("Apple"));
        state.value = null;
        await settled();
        const notices = this.warnings
          .getCalls()
          .filter((call) => call.args[1].id === id);
        assert.strictEqual(
          notices.length,
          2,
          "each select warns once, even after its text is rendered again"
        );
        assert.true(
          notices.every((call) => /placeholder|d_select/.test(call.args[0])),
          "the warning identifies the affected text"
        );
        if (typeof entry === "string") {
          assert
            .dom(".second .d-select__input")
            .hasAttribute(
              "placeholder",
              entry,
              "a warned plain string is still used literally"
            );
        }
      });
    }

    test("declared recipe keys are valid in call-site and customization texts", async function (assert) {
      const config = captureConfig();
      forIdentifier({ recipePrompt: "custom recipe" });
      await mount({
        kindTexts: { recipePrompt: "recipe" },
        texts: { recipePrompt: "caller" },
      });
      await click(".d-select__trigger");
      assert.strictEqual(
        renderSelectText(config.value, "recipePrompt"),
        "custom recipe",
        "a kind-declared key is accepted at both layers, and the customization wins"
      );
    });
  });

  module("development assertions", function () {
    const wrongType = /text "placeholder" must be a string/;
    for (const [name, entry, message] of [
      ["number entry", 42, wrongType],
      ["boolean entry", false, wrongType],
      ["array entry", ["text"], /got an array/],
      ["object without a translation key", {}, wrongType],
      [
        "translation object with a non-string key",
        { translationKey: 42 },
        wrongType,
      ],
      [
        "translation key under another name",
        { key: "d_select.placeholder" },
        wrongType,
      ],
      [
        "unexpanded interpolation string",
        "Choose %{count}",
        /contains an unexpanded "%\{" placeholder/,
      ],
      [
        "throwing function",
        () => {
          throw new Error("text failure");
        },
        /threw: text failure/,
      ],
      [
        "non-string function result",
        () => 42,
        /must return a string, null or undefined, got number/,
      ],
    ]) {
      test(`rejects a ${name}`, async function (assert) {
        await expectAssertion(
          assert,
          () => mount({ texts: { placeholder: entry } }),
          message
        );
      });
    }

    test("rejects a cycle between different texts", async function (assert) {
      await expectAssertion(
        assert,
        () =>
          mount({
            texts: {
              placeholder: (_values, context) =>
                context.text("searchPlaceholder"),
              searchPlaceholder: (_values, context) =>
                context.text("placeholder"),
            },
          }),
        /reads itself through another text/
      );
    });

    test("rejects kindTexts without kind", async function (assert) {
      await expectAssertion(
        assert,
        () =>
          mount({
            kind: undefined,
            kindTexts: { placeholder: "Recipe prompt" },
          }),
        /kind/i
      );
    });

    test("rejects kindTextWrappers without kind", async function (assert) {
      await expectAssertion(
        assert,
        () =>
          mount({
            kind: undefined,
            wrappers: { placeholder: (final) => final },
          }),
        /kind/i
      );
    });

    test("rejects a recipe key colliding with a core key ignoring case", async function (assert) {
      await expectAssertion(
        assert,
        () => mount({ kindTexts: { NoResults: "Misspelled core key" } }),
        /NoResults|collid|core/i
      );
    });

    test("rejects a translation missing its required interpolation values", async function (assert) {
      await expectAssertion(
        assert,
        () =>
          mount({
            texts: { placeholder: { translationKey: "d_select.option_added" } },
          }),
        /needs a value the text doesn't pass/
      );
    });

    for (const key of REQUIRED) {
      test(`rejects whitespace-only required ${key}`, async function (assert) {
        const row = USES.find((use) => use.key === key);
        stubTouch(this.owner, [row]);
        await expectAssertion(
          assert,
          (failed) =>
            drive(row, { texts: { [key]: " \t\n " } }, () => {}, failed),
          new RegExp(key)
        );
      });

      test(`rejects a wrapper on required ${key}`, async function (assert) {
        await expectAssertion(
          assert,
          () =>
            mount({
              noneOption: key === "noneLabel",
              loadingStatus: key === "loadingLabel",
              wrappers: { [key]: (final) => final },
            }),
          new RegExp(key)
        );
      });
    }

    test("empty ariaLabel is allowed with ariaLabelledBy and omitted on every surface", async function (assert) {
      await mount({
        mobile: true,
        labelledBy: "texts-caption",
        texts: { ariaLabel: "" },
      });
      assert
        .dom(".d-select__trigger")
        .doesNotHaveAttribute(
          "aria-label",
          "the visible caption replaces the trigger name"
        );
      await click(".d-select__trigger");
      for (const selector of [
        "[role='dialog']",
        ".d-select__filter",
        "[role='listbox']",
      ]) {
        assert
          .dom(selector)
          .exists("the named surface is rendered")
          .doesNotHaveAttribute("aria-label", "the empty label is omitted")
          .hasAttribute(
            "aria-labelledby",
            "texts-caption",
            "the caption names this surface"
          );
      }
    });
  });
});

const DEFAULT_LOCALE_KEYS = {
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

const SAMPLE_VALUES = {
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
async function resolvedSnapshot(context, configuration = {}) {
  const captured = tracked(undefined);
  customizeSelects((selects) =>
    selects.forIdentifier("texts-unit", (spec) =>
      spec.content((items, resolved) => {
        captured.value = resolved.config;
        return items;
      })
    )
  );
  const state = tracked(configuration);
  context.configuration = state;
  await render(
    <template>
      <DSelect
        @identifier="texts-unit"
        @kind="texts-unit-kind"
        @kindTexts={{state.value.kindTexts}}
        @kindTextWrappers={{state.value.wrappers}}
        @multiple={{state.value.multiple}}
        @options={{state.value.options}}
        @texts={{state.value.texts}}
      />
    </template>
  );
  await click(".d-select__trigger");
  return captured.value;
}

module("Integration | ui-kit | select | texts | resolution", function (hooks) {
  setupRenderingTest(hooks);

  test("DEFAULT_SELECT_TEXTS is frozen and lists exactly the engine keys", function (assert) {
    assert.true(Object.isFrozen(DEFAULT_SELECT_TEXTS), "the map is immutable");
    assert.deepEqual(
      Object.keys(DEFAULT_SELECT_TEXTS).sort(),
      [
        ...Object.keys(DEFAULT_LOCALE_KEYS),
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
    const options = await resolvedSnapshot(this);
    assert.strictEqual(
      typeof options,
      "object",
      "a real select published its resolved config"
    );
    for (const [key, locale] of Object.entries(DEFAULT_LOCALE_KEYS)) {
      assert.strictEqual(
        renderSelectText(options, key, SAMPLE_VALUES),
        i18n(`d_select.${locale}`, SAMPLE_VALUES),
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
        renderSelectText(options, key, SAMPLE_VALUES),
        expected,
        `${key} has its contracted default`
      );
    }
  });

  test("the default noResults text names a query only when there is one", async function (assert) {
    const options = await resolvedSnapshot(this);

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
    const options = await resolvedSnapshot(this, { multiple: true });
    assert.strictEqual(
      renderSelectText(options, "placeholder"),
      i18n("d_select.add_placeholder"),
      "multiple selects use the add prompt"
    );
  });

  test("a retained snapshot preserves its multiple context", async function (assert) {
    const options = await resolvedSnapshot(this, {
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
      ...Object.keys(DEFAULT_LOCALE_KEYS),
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
      const options = await resolvedSnapshot(this, { texts });
      for (const key of keys) {
        assert.strictEqual(
          renderSelectText(options, key, SAMPLE_VALUES),
          form === "translation" ? i18n("d_select.retry") : `custom ${key}`,
          `${form}: ${key} accepts ${form}`
        );
      }
    }
  });

  test("translation objects receive interpolation values and plural counts", async function (assert) {
    const options = await resolvedSnapshot(this, {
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
      const options = await resolvedSnapshot(this, {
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
    const options = await resolvedSnapshot(this, {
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
    const options = await resolvedSnapshot(this, {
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
    const options = await resolvedSnapshot(this, {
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
    const options = await resolvedSnapshot(this, {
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

  test("a wrapper returning null or undefined defers to final", async function (assert) {
    for (const result of [null, undefined]) {
      const options = await resolvedSnapshot(this, {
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
      const options = await resolvedSnapshot(this, {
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
      const options = await resolvedSnapshot(this, {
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

module("Integration | ui-kit | select | texts | locale", function () {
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
});

module("Integration | ui-kit | select | texts | fallback", function (hooks) {
  setupTest(hooks);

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
