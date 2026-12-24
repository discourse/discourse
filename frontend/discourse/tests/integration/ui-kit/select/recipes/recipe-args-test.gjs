import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { resetTagSourceCache } from "discourse/lib/tag-source";
import Site from "discourse/models/site";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { extendSelects } from "discourse/tests/helpers/ui-kit/select/select-extension-helpers";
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
const CONTENT_CLASS = "call-site-list-class";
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
 * - `list: true`: it renders its rows in the page, so it has no popup to take `contentClass`.
 * - `value`: one value it holds, or the first of `values`.
 * - `holdsNone: false`: it can't hold none, so it takes no none arguments.
 * - `data`: the records it lists, when the caller passes them.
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
    emit: "ids",
    values: () =>
      Site.current()
        .categories.slice(0, 2)
        .map(({ id }) => id),
  },
  {
    name: "DSelectCategoryFilter",
    component: DSelectCategoryFilter,
    single: true,
    field: false,
    value: () => Site.current().categories[0],
  },
  {
    name: "DSelectColorPalette",
    component: DSelectColorPalette,
    single: true,
    data: { palettes: [DRACULA] },
    value: () => 2,
  },
  {
    name: "DSelectColorPaletteList",
    component: DSelectColorPaletteList,
    single: true,
    field: false,
    list: true,
    data: { palettes: [DRACULA] },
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
    values: () => [1, 2],
  },
  {
    name: "DSelectGroup",
    component: DSelectGroup,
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
    values: () => ["Languages", "Frameworks"],
  },
  {
    name: "DSelectTimezone",
    component: DSelectTimezone,
    values: () => ["Europe/Lisbon", "Asia/Tokyo"],
  },
  {
    name: "DSelectTopic",
    component: DSelectTopic,
    values: () => [11, 12],
  },
  {
    name: "DSelectTopicList",
    component: DSelectTopicList,
    field: false,
    list: true,
    values: () => [11, 12],
  },
  {
    name: "DSelectUser",
    component: DSelectUser,
    values: () => ["sam", "eve"],
  },
];

/** One value a recipe holds. */
function oneValue(recipe) {
  return recipe.value ? recipe.value() : recipe.values()[0];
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
        dSelect(root)
          .combobox()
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
        .dom(dSelect(root).combobox())
        .hasAttribute("aria-required", "true", "it is marked required");
    },
  },
  clearMode: {
    args: (recipe) => ({ clearMode: "button", value: oneValue(recipe) }),
    async check(assert, root) {
      assert
        .dSelect(root)
        .hasClear("the field's clear mode shows a clear button");
    },
  },
  describedBy: {
    args: () => ({ describedBy: "probe-description" }),
    async check(assert, root) {
      assert.true(
        dSelect(root)
          .combobox()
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
      const combobox = dSelect(root).combobox();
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
        .dom(dSelect(root).combobox())
        .hasAttribute("aria-invalid", "true", "it is marked invalid");
    },
  },
  maximum: {
    args: (recipe) => ({
      maximum: 2,
      multiple: true,
      value: recipe.values().slice(0, 2),
    }),
    async check(assert, root) {
      await openWithOptions(root);
      assert
        .dSelect(root)
        .hasMessage("limit", undefined, "it stops at the field's maximum");
    },
  },
  minimum: {
    args: (recipe) => ({
      minimum: 2,
      multiple: true,
      value: [oneValue(recipe)],
    }),
    async check(assert, root) {
      await openWithOptions(root);
      assert
        .dSelect(root)
        .hasMessage("limit", undefined, "it asks for the field's minimum");
    },
  },
  multiple: {
    args: (recipe) => ({ multiple: true, value: [oneValue(recipe)] }),
    async check(assert, root) {
      assert.dSelect(root).isMultiple("it holds several values");
    },
  },
  noneOption: {
    args: () => ({ noneOption: true, value: null }),
    async check(assert, root) {
      await dSelect(root).open();
      assert
        .dSelect(root)
        .hasNoneOption(undefined, "the field's none rule offers a none option");
    },
  },
};

/** Opens the list, searching when a recipe lists nothing before a query. */
async function openWithOptions(root) {
  const select = dSelect(root);
  await select.open();
  if (!select.optionElements().length) {
    await select.search("e");
  }
}

/**
 * The form field arguments a recipe owes: none arguments only if it can hold none, and the
 * multi-value ones only if it can hold several.
 */
function fieldArgsOf(recipe) {
  return FORM_FIELD_ARGS.filter(
    (key) =>
      !(recipe.single && ["maximum", "minimum", "multiple"].includes(key)) &&
      !(
        recipe.holdsNone === false &&
        (key === "noneOption" || key === "clearMode")
      )
  );
}

/**
 * Wraps `assert` so every message it records starts with the recipe's name, which tells
 * which recipe failed when one test checks them all.
 */
function nameAssertions(assert, name) {
  return new Proxy(assert, {
    get(target, key, receiver) {
      if (key === "pushResult") {
        return (result) =>
          target.pushResult({
            ...result,
            message: `${name}: ${result.message}`,
          });
      }
      return Reflect.get(target, key, receiver);
    },
  });
}

/**
 * Records, for every config step on the shared identifier, its instance context and the text
 * keys the select was given.
 */
function watchIdentifier() {
  const watched = { seen: [], textKeys: new Set() };
  extendSelects((selects) =>
    selects.forIdentifier(IDENTIFIER, (spec) =>
      spec.config((current, context) => {
        watched.seen.push(context.instanceContext);
        Object.keys(current.texts ?? {}).forEach((k) =>
          watched.textKeys.add(k)
        );
      })
    )
  );
  return watched;
}

/** How each shared argument shows that a recipe passed it on. */
const PROBES = {
  async contentClass(assert) {
    await dSelect().open();
    assert.true(
      !!dSelect().panelElement().closest(`.${CONTENT_CLASS}`),
      "its open list carries the call site's class"
    );
  },
  identifier(assert, { seen }) {
    assert.true(seen.length > 0, "an extension for its identifier runs");
  },
  instanceContext(assert, { seen }) {
    assert.true(
      seen.length > 0 && seen.every((context) => context === INSTANCE_CONTEXT),
      "extensions receive its instance context"
    );
  },
  lockedValues(assert) {
    assert.strictEqual(
      dSelect()
        .chips()
        .filter((chip) => chip.locked).length,
      1,
      "the locked held value can't be removed"
    );
  },
  async selectedIcon(assert) {
    const select = dSelect();
    await select.open();
    if (!select.optionElements().length) {
      await select.search("e");
    }
    assert.strictEqual(
      dSelect().options()[0]?.selectedIcon,
      "star",
      "its icon marks the held options"
    );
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

    test("every field recipe forwards the field's arguments", async function (assert) {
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
          const named = nameAssertions(
            assert,
            `${recipe.name} ${group.map((key) => `@${key}`).join(", ")}`
          );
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
                @maximum={{probeArgs.maximum}}
                @minimum={{probeArgs.minimum}}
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
              named,
              document.querySelector(".d-select")
            );
          }
        }
      }
    });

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
        [...MULTI_RECIPE_ARGS].sort(),
        "a newly shared argument needs a probe here"
      );
    });

    test("every multiple recipe keeps a locked value through a change", async function (assert) {
      for (const recipe of RECIPES.filter(({ single }) => !single)) {
        const named = nameAssertions(assert, recipe.name);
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

        const select = dSelect();
        const chips = select.chips();
        named.true(
          chips.some((chip) => chip.locked),
          "the locked value's chip can't be removed"
        );

        await select.remove(chips.find((chip) => !chip.locked).value);
        const keys = emitted.at(-1)?.map(key) ?? [];
        named.deepEqual(
          keys.map(String),
          [lockedKey],
          "the change still holds the locked value, and only it"
        );
      }
    });

    // One render per recipe checks every shared argument, so the recipes share one test.
    test("every recipe forwards the shared arguments", async function (assert) {
      const { seen, textKeys } = watchIdentifier();

      for (const recipe of RECIPES) {
        const named = nameAssertions(assert, recipe.name);
        const keys = [
          ...(recipe.single ? RECIPE_ARGS : MULTI_RECIPE_ARGS),
        ].filter((key) => !(recipe.list && key === "contentClass"));
        const value = recipe.single ? recipe.value() : recipe.values();
        const lockedValues = recipe.locked?.() ?? recipe.values?.().slice(0, 1);
        const data = recipe.data ?? {};
        const Recipe = recipe.component;
        seen.length = 0;
        textKeys.clear();

        await render(
          <template>
            <Recipe
              @contentClass={{CONTENT_CLASS}}
              @emit={{recipe.emit}}
              @fonts={{data.fonts}}
              @identifier={{IDENTIFIER}}
              @instanceContext={{INSTANCE_CONTEXT}}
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
          await PROBES[key](named, { seen });
        }

        const block = recipe.name
          .replace(/(?<=.)(?=[A-Z])/g, "-")
          .toLowerCase();
        named
          .dom(".d-select")
          .hasClass(block, "the root carries the recipe's own block");

        // A text every select may get from one extension for all of them must not warn
        // on selects whose kind lacks it, so every recipe text is reserved.
        named.deepEqual(
          [...textKeys].filter(
            (k) => !isCoreTextKey(k) && !RECIPE_TEXT_KEYS.has(k)
          ),
          [],
          "every text of its own is in RECIPE_TEXT_KEYS"
        );
      }
    });
  }
);
