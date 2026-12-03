import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import { resetTagSourceCache } from "discourse/lib/tag-source";
import Site from "discourse/models/site";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import {
  FORM_FIELD_ARGS,
  MULTI_RECIPE_ARGS,
  RECIPE_ARGS,
} from "discourse/ui-kit/select/recipes/-internals/recipe-args";
import DSelectBadge from "discourse/ui-kit/select/recipes/badges/d-select-badge";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import DSelectCategoryFilter from "discourse/ui-kit/select/recipes/categories/d-select-category-filter";
import DSelectColorPalette from "discourse/ui-kit/select/recipes/color-palettes/d-select-color-palette";
import DSelectFont from "discourse/ui-kit/select/recipes/fonts/d-select-font";
import DSelectFormTemplate from "discourse/ui-kit/select/recipes/form-templates/d-select-form-template";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import DSelectPeriod from "discourse/ui-kit/select/recipes/periods/d-select-period";
import DSelectPermission from "discourse/ui-kit/select/recipes/permissions/d-select-permission";
import DSelectTag from "discourse/ui-kit/select/recipes/tags/d-select-tag";
import DSelectTagFilter from "discourse/ui-kit/select/recipes/tags/d-select-tag-filter";
import DSelectTagGroup from "discourse/ui-kit/select/recipes/tags/d-select-tag-group";
import DSelectTimezone from "discourse/ui-kit/select/recipes/timezones/d-select-timezone";
import DSelectTopic from "discourse/ui-kit/select/recipes/topics/d-select-topic";
import DSelectTopicList from "discourse/ui-kit/select/recipes/topics/d-select-topic-list";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";

const IDENTIFIER = "recipe-args";
const LEGACY_KIND = "recipe-args-kind";
const INSTANCE_CONTEXT = Object.freeze({ caller: "recipe-args" });

/**
 * Each recipe holding two values, the first locked (by name where the recipe holds objects).
 * Values are left unresolved where the recipe would fetch them, since a locked chip doesn't
 * depend on its label.
 */
const RECIPES = [
  {
    name: "DSelectGroup",
    component: DSelectGroup,
    emit: "names",
    value: () => ["staff", "support"],
  },
  { name: "DSelectUser", component: DSelectUser, value: () => ["sam", "eve"] },
  {
    name: "DSelectLocale",
    component: DSelectLocale,
    value: () => ["en", "fr"],
  },
  {
    name: "DSelectTag",
    component: DSelectTag,
    // Known ids and a differently cased name: the lock must reach the id the tag is held by.
    value: () => [
      { id: 5, name: "JavaScript" },
      { id: 6, name: "ruby" },
    ],
    locked: () => ["javascript"],
    key: (tag) => tag.name,
    lockedKey: "JavaScript",
  },
  {
    name: "DSelectTagGroup",
    component: DSelectTagGroup,
    value: () => ["Languages", "Frameworks"],
  },
  {
    name: "DSelectTagFilter",
    component: DSelectTagFilter,
    value: () => [
      { id: 1, name: "JavaScript" },
      { id: 2, name: "ruby" },
    ],
    locked: () => ["JavaScript"],
    key: (tag) => tag.name,
    lockedKey: "JavaScript",
  },
  {
    name: "DSelectCategory",
    component: DSelectCategory,
    emit: "ids",
    value: () =>
      Site.current()
        .categories.slice(0, 2)
        .map(({ id }) => id),
  },
  { name: "DSelectTopic", component: DSelectTopic, value: () => [11, 12] },
  {
    name: "DSelectTopicList",
    component: DSelectTopicList,
    value: () => [11, 12],
  },
  {
    name: "DSelectCategoryFilter",
    component: DSelectCategoryFilter,
    single: true,
  },
  { name: "DSelectBadge", component: DSelectBadge, single: true },
  { name: "DSelectPeriod", component: DSelectPeriod, single: true },
];

/**
 * Each recipe a FormKit select field can take, with one value it accepts and the data it needs.
 * `holdsNone: false` marks a recipe that can't hold none, so it takes no none arguments.
 */
const FIELD_RECIPES = [
  {
    name: "DSelectBadge",
    component: DSelectBadge,
    single: true,
    data: {
      options: [
        { id: 1, name: "Spark" },
        { id: 2, name: "Glow" },
      ],
    },
    value: () => 1,
  },
  {
    name: "DSelectCategory",
    component: DSelectCategory,
    emit: "ids",
    value: () => Site.current().categories[0].id,
  },
  {
    name: "DSelectColorPalette",
    component: DSelectColorPalette,
    single: true,
    data: {
      palettes: [
        {
          id: 2,
          name: "Dracula",
          is_dark: true,
          colors: [
            { name: "primary", hex: "dddddd" },
            { name: "secondary", hex: "222222" },
            { name: "tertiary", hex: "bd93f9" },
          ],
        },
      ],
    },
    value: () => 2,
  },
  {
    name: "DSelectFont",
    component: DSelectFont,
    single: true,
    data: {
      fonts: [
        { value: "times_new_roman", name: "Times New Roman" },
        { value: "arial", name: "Arial" },
      ],
    },
    value: () => "arial",
  },
  {
    name: "DSelectFormTemplate",
    component: DSelectFormTemplate,
    value: () => 1,
  },
  {
    name: "DSelectGroup",
    component: DSelectGroup,
    emit: "names",
    value: () => "staff",
  },
  { name: "DSelectLocale", component: DSelectLocale, value: () => "en" },
  {
    name: "DSelectPeriod",
    component: DSelectPeriod,
    single: true,
    holdsNone: false,
    value: () => "monthly",
  },
  {
    name: "DSelectPermission",
    component: DSelectPermission,
    single: true,
    holdsNone: false,
    data: {
      options: [
        { id: "view", name: "Viewer" },
        { id: "edit", name: "Editor" },
      ],
    },
    value: () => "edit",
  },
  {
    name: "DSelectTag",
    component: DSelectTag,
    value: () => ({ id: 5, name: "JavaScript" }),
  },
  {
    name: "DSelectTagGroup",
    component: DSelectTagGroup,
    value: () => "Languages",
  },
  {
    name: "DSelectTimezone",
    component: DSelectTimezone,
    single: true,
    value: () => "Europe/Lisbon",
  },
  { name: "DSelectTopic", component: DSelectTopic, value: () => 11 },
  { name: "DSelectUser", component: DSelectUser, value: () => "sam" },
];

/** The element a select's ARIA state is read from: its typeahead input, else its root. */
function comboboxOf(root) {
  return root.matches("[role='combobox']")
    ? root
    : root.querySelector("[role='combobox']");
}

/**
 * How each form field argument shows that a recipe passed it on: the arguments to render with
 * (beside the recipe's data), and the check.
 */
const FIELD_PROBES = {
  ariaLabelledBy: {
    args: () => ({ ariaLabelledBy: "probe-label" }),
    async check(assert, root) {
      assert.true(
        comboboxOf(root)
          .getAttribute("aria-labelledby")
          ?.split(/\s+/)
          .includes("probe-label"),
        "the field's label names it"
      );
    },
  },
  ariaRequired: {
    args: () => ({ ariaRequired: true }),
    async check(assert, root) {
      assert
        .dom(comboboxOf(root))
        .hasAttribute("aria-required", "true", "it is marked required");
    },
  },
  clearMode: {
    args: (recipe) => ({ clearMode: "button", value: recipe.value() }),
    async check(assert, root) {
      assert
        .dom(".d-select__clear", root)
        .exists("the field's clear mode shows a clear button");
    },
  },
  describedBy: {
    args: () => ({ describedBy: "probe-description" }),
    async check(assert, root) {
      assert.true(
        comboboxOf(root)
          .getAttribute("aria-describedby")
          ?.split(/\s+/)
          .includes("probe-description"),
        "the field's description describes it"
      );
    },
  },
  disabled: {
    args: () => ({ disabled: true }),
    async check(assert, root) {
      const combobox = comboboxOf(root);
      assert.true(
        combobox.disabled || combobox.getAttribute("aria-disabled") === "true",
        "it is disabled"
      );
    },
  },
  id: {
    args: () => ({ id: "probe-field" }),
    async check(assert, root) {
      const element = document.getElementById("probe-field");
      assert.true(
        !!element && (element === root || root.contains(element)),
        "the field's id lands on the select"
      );
    },
  },
  invalid: {
    args: () => ({ invalid: true }),
    async check(assert, root) {
      assert
        .dom(comboboxOf(root))
        .hasAttribute("aria-invalid", "true", "it is marked invalid");
    },
  },
  multiple: {
    args: (recipe) => ({ multiple: true, value: [recipe.value()] }),
    async check(assert, root) {
      assert.dom(root).hasClass("--multiple", "it holds several values");
    },
  },
  noneOption: {
    args: () => ({ noneOption: true, value: null }),
    async check(assert, root) {
      await dSelect(root).open();
      assert
        .dom("[role='option'].--none")
        .exists("the field's none rule offers a none option");
    },
  },
};

/** The form field arguments a recipe owes: none arguments only if it can hold none. */
function fieldArgsOf(recipe) {
  return FORM_FIELD_ARGS.filter(
    (key) =>
      !(recipe.single && key === "multiple") &&
      !(
        recipe.holdsNone === false &&
        (key === "noneOption" || key === "clearMode")
      )
  );
}

/** A chip's remove button, locked or not. */
function removeButton(locked) {
  return document.querySelector(
    `.d-select__chip${locked ? ".--locked" : ":not(.--locked)"} .d-select__chip-remove`
  );
}

/** Records the instance context of every config step for the shared identifier. */
function watchIdentifier() {
  const seen = [];
  withPluginApi((api) =>
    api.registerValueTransformer("select-customizations", ({ value }) =>
      value.forIdentifier(IDENTIFIER, (spec) =>
        spec.config((_current, context) => {
          seen.push(context.instanceContext);
        })
      )
    )
  );
  return seen;
}

/** How each shared argument shows that a recipe passed it on. */
const PROBES = {
  identifier(assert, { seen }) {
    assert.true(seen.length > 0, "a customization for its identifier runs");
  },
  instanceContext(assert, { seen }) {
    assert.true(
      seen.length > 0 && seen.every((context) => context === INSTANCE_CONTEXT),
      "customizations receive its instance context"
    );
  },
  legacyKind(assert) {
    assert.dom(".d-select").hasClass(LEGACY_KIND, "the root carries its kind");
  },
  lockedValues(assert) {
    assert
      .dom(".d-select__chip.--locked")
      .exists({ count: 1 }, "the locked held value can't be removed");
  },
};

module(
  "Integration | ui-kit | select | recipes | shared arguments",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      resetTagSourceCache();
      this.siteSettings.available_locales = [
        {
          value: "en",
          name: "English",
          native_name: "English",
          localized_name: "English",
        },
        {
          value: "fr",
          name: "French (Français)",
          native_name: "Français",
          localized_name: "French",
        },
      ];
      this.owner.lookup("service:site").groups = [
        { id: 3, name: "staff", automatic: true },
        { id: 41, name: "support" },
      ];
      pretender.get("/u/search/users", () => response({ users: [] }));
      pretender.get("/tags/filter/search", () => response({ results: [] }));
      pretender.get("/tag_groups/filter/search", () =>
        response({ results: [] })
      );
      pretender.get("/search/query", () => response({ topics: [] }));
      pretender.get("/topics/lookup.json", () => response({ topics: [] }));
      pretender.get("/form-templates.json", () =>
        response({ form_templates: [{ id: 1, name: "Bug report" }] })
      );
    });

    test("every form field argument has a probe", function (assert) {
      assert.deepEqual(
        Object.keys(FIELD_PROBES).sort(),
        [...FORM_FIELD_ARGS].sort(),
        "a new form field argument needs a probe here"
      );
    });

    for (const recipe of FIELD_RECIPES) {
      for (const key of fieldArgsOf(recipe)) {
        test(`${recipe.name} forwards the field's @${key}`, async function (assert) {
          const Recipe = recipe.component;
          const data = recipe.data ?? {};
          const probeArgs = FIELD_PROBES[key].args(recipe);

          await render(
            <template>
              <span id="probe-label">Probe</span>
              <span id="probe-description">About the probe</span>
              <Recipe
                @ariaLabelledBy={{probeArgs.ariaLabelledBy}}
                @ariaRequired={{probeArgs.ariaRequired}}
                @clearMode={{probeArgs.clearMode}}
                @describedBy={{probeArgs.describedBy}}
                @disabled={{probeArgs.disabled}}
                @emit={{recipe.emit}}
                @fonts={{data.fonts}}
                @id={{probeArgs.id}}
                @invalid={{probeArgs.invalid}}
                @multiple={{probeArgs.multiple}}
                @noneOption={{probeArgs.noneOption}}
                @options={{data.options}}
                @palettes={{data.palettes}}
                @value={{probeArgs.value}}
              />
            </template>
          );

          await FIELD_PROBES[key].check(
            assert,
            document.querySelector(".d-select")
          );
        });
      }
    }

    test("every shared argument has a probe", function (assert) {
      assert.deepEqual(
        Object.keys(PROBES).sort(),
        [...MULTI_RECIPE_ARGS].sort(),
        "a newly shared argument needs a probe here"
      );
    });

    for (const recipe of RECIPES.filter(({ single }) => !single)) {
      test(`${recipe.name} keeps a locked value through a change`, async function (assert) {
        const value = recipe.value();
        const lockedValues = recipe.locked?.() ?? value.slice(0, 1);
        const lockedKey = recipe.lockedKey ?? String(lockedValues[0]);
        const key = recipe.key ?? String;
        const emitted = [];
        const onChange = (next) => emitted.push(next);
        const Recipe = recipe.component;

        await render(
          <template>
            <Recipe
              @emit={{recipe.emit}}
              @lockedValues={{lockedValues}}
              @multiple={{true}}
              @onChange={{onChange}}
              @value={{value}}
            />
          </template>
        );

        await click(removeButton(true));
        assert.deepEqual(emitted, [], "the locked chip removes nothing");

        await click(removeButton(false));
        const keys = emitted.at(-1)?.map(key) ?? [];
        assert.deepEqual(
          keys.map(String),
          [lockedKey],
          "the change still holds the locked value, and only it"
        );
      });
    }

    for (const recipe of RECIPES) {
      test(`${recipe.name} forwards the shared arguments`, async function (assert) {
        const seen = watchIdentifier();
        const value = recipe.single ? undefined : recipe.value();
        const lockedValues = recipe.locked?.() ?? value?.slice(0, 1);
        const Recipe = recipe.component;

        await render(
          <template>
            <Recipe
              @emit={{recipe.emit}}
              @identifier={{IDENTIFIER}}
              @instanceContext={{INSTANCE_CONTEXT}}
              @legacyKind={{LEGACY_KIND}}
              @lockedValues={{lockedValues}}
              @multiple={{if recipe.single false true}}
              @value={{value}}
            />
          </template>
        );

        const keys = recipe.single ? RECIPE_ARGS : MULTI_RECIPE_ARGS;
        for (const key of keys) {
          PROBES[key](assert, { seen });
        }
      });
    }
  }
);
