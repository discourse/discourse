import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { registerDeprecationHandler } from "discourse/lib/deprecated";
import { withPluginApi } from "discourse/lib/plugin-api";
import { resetTagSourceCache } from "discourse/lib/tag-source";
import Site from "discourse/models/site";
import { clearCallbacks } from "discourse/select-kit/lib/plugin-api";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import DeprecationCounter from "discourse/tests/helpers/deprecation-counter";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";
import {
  isCoreTextKey,
  RECIPE_TEXT_KEYS,
} from "discourse/ui-kit/select/-internals/engine/select-texts";
import {
  FORM_FIELD_ARGS,
  MULTI_RECIPE_ARGS,
  RECIPE_ARGS,
} from "discourse/ui-kit/select/recipes/-internals/recipe-args";
import DSelectBadge from "discourse/ui-kit/select/recipes/badges/d-select-badge";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import DSelectCategoryFilter from "discourse/ui-kit/select/recipes/categories/d-select-category-filter";
import DSelectColorPalette from "discourse/ui-kit/select/recipes/color-palettes/d-select-color-palette";
import DSelectColorPaletteList from "discourse/ui-kit/select/recipes/color-palettes/d-select-color-palette-list";
import DSelectFont from "discourse/ui-kit/select/recipes/fonts/d-select-font";
import DSelectFormTemplate from "discourse/ui-kit/select/recipes/form-templates/d-select-form-template";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import DSelectNotificationLevel from "discourse/ui-kit/select/recipes/notification-levels/d-select-notification-level";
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

/** Every recipe module, to check that the table below lists each one. */
const RECIPE_MODULES = import.meta.glob(
  "../../../../../app/ui-kit/select/recipes/**/d-select-*.gts",
  { eager: true }
);

const DRACULA = {
  id: 2,
  name: "Dracula",
  is_dark: true,
  colors: [
    { name: "primary", hex: "dddddd" },
    { name: "secondary", hex: "222222" },
    { name: "tertiary", hex: "bd93f9" },
  ],
};

/**
 * Every recipe, with what the shared and form field tests need to render it:
 *
 * - `single`: it holds one value. Otherwise `values` gives two it holds, the first locked (by
 *   name where it holds objects); values are left unresolved where the recipe would fetch them,
 *   since a locked chip doesn't depend on its label.
 * - `field: false`: a FormKit field can't hold it (a topic-list filter, or a list with no
 *   trigger).
 * - `value`: one value it holds, or the first of `values`.
 * - `holdsNone: false`: it can't hold none, so it takes no none arguments.
 * - `data`: the records it lists, when the caller passes them.
 * - `legacyKind`: its call sites replaced select-kit components, so it takes `@legacyKind`. Every
 *   other recipe ignores it.
 */
const RECIPES = [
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
    legacyKind: true,
    emit: "ids",
    values: () =>
      Site.current()
        .categories.slice(0, 2)
        .map(({ id }) => id),
  },
  {
    name: "DSelectCategoryFilter",
    component: DSelectCategoryFilter,
    legacyKind: true,
    single: true,
    field: false,
    value: () => Site.current().categories[0],
  },
  {
    name: "DSelectColorPalette",
    component: DSelectColorPalette,
    legacyKind: true,
    single: true,
    data: { palettes: [DRACULA] },
    value: () => 2,
  },
  {
    name: "DSelectColorPaletteList",
    component: DSelectColorPaletteList,
    single: true,
    field: false,
    data: { palettes: [DRACULA] },
    value: () => 2,
  },
  {
    name: "DSelectFont",
    component: DSelectFont,
    legacyKind: true,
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
    legacyKind: true,
    values: () => [1, 2],
  },
  {
    name: "DSelectGroup",
    component: DSelectGroup,
    legacyKind: true,
    emit: "names",
    values: () => ["staff", "support"],
  },
  {
    name: "DSelectLocale",
    component: DSelectLocale,
    values: () => ["en", "fr"],
  },
  {
    name: "DSelectNotificationLevel",
    component: DSelectNotificationLevel,
    single: true,
    holdsNone: false,
    data: {
      options: [
        { id: 3, name: "Watching", icon: "d-watching" },
        { id: 1, name: "Normal", icon: "d-regular" },
      ],
    },
    value: () => 3,
  },
  {
    name: "DSelectPeriod",
    component: DSelectPeriod,
    legacyKind: true,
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
    legacyKind: true,
    // Known ids and a differently cased name: the lock must reach the id the tag is held by.
    values: () => [
      { id: 5, name: "JavaScript" },
      { id: 6, name: "ruby" },
    ],
    locked: () => ["javascript"],
    key: (tag) => tag.name,
    lockedKey: "JavaScript",
  },
  {
    name: "DSelectTagFilter",
    component: DSelectTagFilter,
    legacyKind: true,
    field: false,
    values: () => [
      { id: 1, name: "JavaScript" },
      { id: 2, name: "ruby" },
    ],
    locked: () => ["JavaScript"],
    key: (tag) => tag.name,
    lockedKey: "JavaScript",
  },
  {
    name: "DSelectTagGroup",
    component: DSelectTagGroup,
    legacyKind: true,
    values: () => ["Languages", "Frameworks"],
  },
  {
    name: "DSelectTimezone",
    component: DSelectTimezone,
    legacyKind: true,
    values: () => ["Europe/Lisbon", "Asia/Tokyo"],
  },
  {
    name: "DSelectTopic",
    component: DSelectTopic,
    legacyKind: true,
    values: () => [11, 12],
  },
  {
    name: "DSelectTopicList",
    component: DSelectTopicList,
    field: false,
    values: () => [11, 12],
  },
  {
    name: "DSelectUser",
    component: DSelectUser,
    legacyKind: true,
    values: () => ["sam", "eve"],
  },
];

/** One value a recipe holds. */
function oneValue(recipe) {
  return recipe.value ? recipe.value() : recipe.values()[0];
}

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
/** Field arguments that only add attributes, so several fit in one render. */
const ATTRIBUTE_FIELD_ARGS = new Set([
  "ariaLabelledBy",
  "ariaRequired",
  "describedBy",
  "id",
  "invalid",
]);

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
    args: (recipe) => ({ clearMode: "button", value: oneValue(recipe) }),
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
    args: (recipe) => ({ multiple: true, value: [oneValue(recipe)] }),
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

/** Every `modifySelectKit` notice fired in this module, recorded by one handler. */
const notices = [];
let noticeHandlerRegistered = false;

/**
 * Registers a legacy callback under the shared legacy kind and records its notices, so a probe
 * can tell that a recipe passed `@legacyKind` on without the root rendering it.
 */
function watchLegacyKind() {
  notices.length = 0;
  if (!noticeHandlerRegistered) {
    registerDeprecationHandler((message, options) => {
      if (
        options?.id?.startsWith("discourse.legacy-select.modify-select-kit")
      ) {
        notices.push(message);
      }
    });
    noticeHandlerRegistered = true;
  }
  disableRaiseOnDeprecation();
  sinon.stub(console, "warn");
  sinon.stub(DeprecationCounter.prototype, "incrementCount");
  withPluginApi((api) =>
    api.modifySelectKit(LEGACY_KIND).appendContent(() => {})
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
  async legacyKind(assert) {
    await settled();
    assert.true(
      notices.some((message) => message.includes(`"${LEGACY_KIND}"`)),
      "a legacy callback on its kind is reported"
    );
    assert
      .dom(".d-select")
      .doesNotHaveClass(LEGACY_KIND, "the root never renders it");
  },
  lockedValues(assert) {
    assert
      .dom(".d-select__chip.--locked")
      .exists({ count: 1 }, "the locked held value can't be removed");
  },
  async selectedIcon(assert) {
    if (!document.querySelector("[role='option']")) {
      await dSelect().open();
    }
    if (!document.querySelector("[role='option']")) {
      await dSelect().search("e");
    }
    assert
      .dom("[role='option'] .d-select__option-selected-icon.d-icon-star")
      .exists("its icon marks the held options");
  },
};

module(
  "Integration | ui-kit | select | recipes | shared arguments",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.afterEach(function () {
      clearCallbacks();
      enableRaiseOnDeprecation();
    });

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
      pretender.get("/u/search/users", () =>
        response({ users: [{ username: "eve", name: "Eve" }] })
      );
      pretender.get("/tags/filter/search", () =>
        response({ results: [{ id: 7, name: "elixir", text: "elixir" }] })
      );
      pretender.get("/tag_groups/filter/search", () =>
        response({ results: [{ id: 8, name: "Editors" }] })
      );
      pretender.get("/search/query", () =>
        response({
          topics: [{ id: 13, title: "Evening rides" }],
          posts: [{ id: 130, topic_id: 13 }],
        })
      );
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

    for (const recipe of RECIPES.filter(({ field }) => field !== false)) {
      const keys = fieldArgsOf(recipe);
      // Arguments that only name or describe the field don't change what it holds, so one
      // render checks them all; the rest change the value or state and get a render each.
      const renders = [
        keys.filter((key) => ATTRIBUTE_FIELD_ARGS.has(key)),
        ...keys
          .filter((key) => !ATTRIBUTE_FIELD_ARGS.has(key))
          .map((key) => [key]),
      ].filter((group) => group.length);

      for (const group of renders) {
        test(`${recipe.name} forwards the field's ${group.map((key) => `@${key}`).join(", ")}`, async function (assert) {
          const Recipe = recipe.component;
          const data = recipe.data ?? {};
          const probeArgs = Object.assign(
            {},
            ...group.map((key) => FIELD_PROBES[key].args(recipe))
          );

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

          for (const key of group) {
            await FIELD_PROBES[key].check(
              assert,
              document.querySelector(".d-select")
            );
          }
        });
      }
    }

    test("every recipe is listed", function (assert) {
      const listed = new Set(RECIPES.map(({ component }) => component));
      const unlisted = Object.entries(RECIPE_MODULES)
        .filter(([, recipeModule]) => !listed.has(recipeModule.default))
        .map(([path]) => path.split("/").at(-1));
      assert.true(
        Object.keys(RECIPE_MODULES).length > 0,
        "the recipe modules are found"
      );
      assert.deepEqual(unlisted, [], "a new recipe needs an entry in RECIPES");
    });

    test("every shared argument has a probe", function (assert) {
      assert.deepEqual(
        Object.keys(PROBES).sort(),
        [...MULTI_RECIPE_ARGS, "legacyKind"].sort(),
        "a newly shared argument needs a probe here"
      );
    });

    for (const recipe of RECIPES.filter(({ single }) => !single)) {
      test(`${recipe.name} keeps a locked value through a change`, async function (assert) {
        const value = recipe.values();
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
      const keys = [
        ...(recipe.single ? RECIPE_ARGS : MULTI_RECIPE_ARGS),
        ...(recipe.legacyKind ? ["legacyKind"] : []),
      ];

      // The render is the same whichever argument is probed, so one render checks them all.
      test(`${recipe.name} forwards the shared arguments`, async function (assert) {
        const seen = watchIdentifier();
        watchLegacyKind();
        const value = recipe.single ? recipe.value() : recipe.values();
        const lockedValues = recipe.locked?.() ?? recipe.values?.().slice(0, 1);
        const data = recipe.data ?? {};
        const Recipe = recipe.component;

        await render(
          <template>
            <Recipe
              @emit={{recipe.emit}}
              @fonts={{data.fonts}}
              @identifier={{IDENTIFIER}}
              @instanceContext={{INSTANCE_CONTEXT}}
              @legacyKind={{LEGACY_KIND}}
              @lockedValues={{lockedValues}}
              @multiple={{if recipe.single false true}}
              @options={{data.options}}
              @palettes={{data.palettes}}
              @selectedIcon="star"
              @value={{value}}
            />
          </template>
        );

        for (const key of keys) {
          await PROBES[key](assert, { seen });
        }

        const block = recipe.name
          .replace(/(?<=.)(?=[A-Z])/g, "-")
          .toLowerCase();
        assert
          .dom(".d-select")
          .hasClass(block, "the root carries the recipe's own block");
      });
    }

    for (const recipe of RECIPES.filter(({ legacyKind }) => !legacyKind)) {
      test(`${recipe.name} takes no @legacyKind`, async function (assert) {
        const data = recipe.data ?? {};
        const Recipe = recipe.component;

        await render(
          <template>
            <Recipe
              @fonts={{data.fonts}}
              @legacyKind={{LEGACY_KIND}}
              @options={{data.options}}
              @palettes={{data.palettes}}
            />
          </template>
        );

        assert
          .dom(".d-select")
          .doesNotHaveClass(LEGACY_KIND, "the root carries no old kind");
      });
    }

    // A text every select may get from one customization for all of them must not warn on
    // selects whose kind lacks it, so every recipe text is reserved.
    for (const recipe of RECIPES) {
      test(`${recipe.name}'s own texts are reserved for every select`, async function (assert) {
        const keys = new Set();
        let read = false;
        withPluginApi((api) =>
          api.registerValueTransformer("select-customizations", ({ value }) =>
            value.forIdentifier(IDENTIFIER, (spec) =>
              spec.config((current) => {
                read = true;
                Object.keys(current.texts ?? {}).forEach((k) => keys.add(k));
              })
            )
          )
        );
        const data = recipe.data ?? {};
        const value = recipe.single ? recipe.value() : recipe.values();
        const Recipe = recipe.component;

        await render(
          <template>
            <Recipe
              @emit={{recipe.emit}}
              @fonts={{data.fonts}}
              @identifier={{IDENTIFIER}}
              @multiple={{if recipe.single false true}}
              @options={{data.options}}
              @palettes={{data.palettes}}
              @value={{value}}
            />
          </template>
        );

        assert.true(read, "the recipe's texts were read");
        assert.deepEqual(
          [...keys].filter(
            (k) => !isCoreTextKey(k) && !RECIPE_TEXT_KEYS.has(k)
          ),
          [],
          "every text of its own is in RECIPE_TEXT_KEYS"
        );
      });
    }
  }
);
