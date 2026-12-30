import {
  click,
  fillIn,
  find,
  findAll,
  render,
  triggerKeyEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import FilterNavigationBuilder from "discourse/components/discovery/filter-navigation-builder";
import DMenus from "discourse/float-kit/components/d-menus";
import FilterSuggestions from "discourse/lib/filter-suggestions";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | Discovery | FilterNavigationBuilder",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.tips = [
        { name: "category:", description: "Filter category", priority: 1 },
        { name: "status:", description: "Filter status", priority: 1 },
        { name: "status:open", description: "Open topics" },
        { name: "status:closed", description: "Closed topics" },
        { name: "created-after:", description: "Created after", type: "date" },
      ];
      this.changes = [];
      this.onChange = (value, refresh) => this.changes.push([value, refresh]);
    });

    test("lists only filter names in the add menu", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue=""
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      assert
        .dom(".filter-navigation-builder__add")
        .hasText("Add filter", "labelled while there are no filters")
        .hasClass("btn-icon-text")
        .doesNotHaveClass("no-text");

      await click(".filter-navigation-builder__add");

      assert
        .dom(".filter-navigation-builder__menu .filter-navigation__tip-item")
        .exists({ count: 3 });

      await fillIn(".filter-navigation-builder__menu-search", "stat");
      assert
        .dom(".filter-navigation-builder__menu .filter-navigation__tip-item")
        .exists({ count: 1 })
        .hasAttribute("data-filter", "status:");
    });

    test("ranks filter name matches ahead of description matches", async function (assert) {
      this.tips = [
        {
          name: "category:",
          alias: "categories:",
          description: "Show topics in a category",
        },
        { name: "tag:", description: "Show topics with a tag" },
        { name: "related-topic:" },
        { name: "topic-type:" },
        { name: "topic:", description: "Show specific topics by ID" },
        { name: "locale:", description: "Translations in categories" },
      ];

      await render(
        <template>
          <FilterNavigationBuilder @tips={{this.tips}} />
          <DMenus />
        </template>
      );
      await click(".filter-navigation-builder__add");
      const input = ".filter-navigation-builder__menu-search";
      await fillIn(input, "categories");
      assert.deepEqual(
        findAll(".filter-navigation-builder__menu [data-filter]").map(
          (item) => item.dataset.filter
        ),
        ["category:", "locale:"]
      );
      await fillIn(input, " ToPic ");
      assert.deepEqual(
        findAll(".filter-navigation-builder__menu [data-filter]").map(
          (item) => item.dataset.filter
        ),
        ["topic:", "topic-type:", "related-topic:", "category:", "tag:"]
      );

      await triggerKeyEvent(input, "keydown", "Enter");
      assert.dom(".filter-navigation-token__editor-title").hasText("topic");
    });

    test("keyboard navigation reveals the active filter and selects it", async function (assert) {
      this.tips = Array.from({ length: 25 }, (_, i) => ({
        name: `filter-${i}:`,
      }));
      await render(
        <template>
          <FilterNavigationBuilder @tips={{this.tips}} />
          <DMenus />
        </template>
      );
      await click(".filter-navigation-builder__add");
      const input = find(".filter-navigation-builder__menu-search");
      await triggerKeyEvent(input, "keydown", "ArrowUp");
      const options = findAll('[role="listbox"] [role="option"]');
      const last = options.at(-1);
      assert
        .dom(input)
        .isFocused()
        .hasAttribute("aria-activedescendant", last.id);
      assert.true(last.parentElement.scrollTop > 0);
      await triggerKeyEvent(input, "keydown", "Enter");
      assert
        .dom(".filter-navigation-token__editor-title")
        .hasText(last.dataset.filter.slice(0, -1));
    });

    test("the add button regains its label when the last chip is removed", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="status:open"
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      assert.dom(".filter-navigation-builder__add").hasClass("no-text");

      await click(".filter-navigation-token__remove");

      assert
        .dom(".filter-navigation-builder__add")
        .hasText("Add filter")
        .hasClass("btn-icon-text")
        .doesNotHaveClass("no-text")
        .doesNotHaveClass("btn-icon");
    });

    test("orders the most used filters first", async function (assert) {
      this.tips = [
        { name: "views-min:", type: "number" },
        { name: "assigned:", priority: 1 },
        { name: "users:", priority: 1 },
        { name: "status:", priority: 1 },
        { name: "group:" },
        { name: "tag:", priority: 1 },
        { name: "category:", priority: 1 },
        { name: "zebra:" },
      ];

      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue=""
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      await click(".filter-navigation-builder__add");

      const order = [
        ...document.querySelectorAll(
          ".filter-navigation-builder__menu .filter-navigation__tip-item"
        ),
      ].map((el) => el.dataset.filter);

      assert.deepEqual(order, [
        "category:",
        "tag:",
        "group:",
        "users:",
        "status:",
        "views-min:",
        "assigned:",
        "zebra:",
      ]);
    });

    test("choosing a filter and a value adds a token", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="category:bugs"
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      await click(".filter-navigation-builder__add");
      await click(
        ".filter-navigation-builder__menu .filter-navigation__tip-item[data-filter='status:']"
      );

      assert
        .dom(".filter-navigation-builder__menu")
        .doesNotExist("the list of filters gives way to its values");
      assert
        .dom(".filter-navigation-token__editor-input")
        .isFocused("the values open in the same menu");

      await click(
        ".filter-navigation-token__editor .filter-navigation__tip-item"
      );

      assert.dom(".filter-navigation-token[data-token='status:open']").exists();
      assert.deepEqual(this.changes.at(-1), [
        "category:bugs status:open",
        true,
      ]);
      assert
        .dom(".filter-navigation-builder__add")
        .hasText("", "just an icon once filters are applied")
        .hasClass("no-text")
        .hasClass("btn-icon")
        .doesNotHaveClass("btn-icon-text");
    });

    test("excludes a value and switches the chip back to include", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue=""
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      await click(".filter-navigation-builder__add");
      await click("[data-filter='status:']");
      const mode = ".filter-navigation-token__match-mode";
      assert.dom(`${mode} input[value='include']`).isChecked();
      await click(`${mode} input[value='exclude']`);
      assert.deepEqual(this.changes, []);

      await click(
        ".filter-navigation-token__editor .filter-navigation__tip-item"
      );
      const chip = ".filter-navigation-token__value";
      assert.dom(".filter-navigation-token").hasClass("--excluded");
      assert.dom(".filter-navigation-token__exclude-icon").exists();
      assert
        .dom(chip)
        .hasText("open")
        .hasAttribute("aria-label", "Change excluded status: open");
      assert.deepEqual(this.changes.at(-1), ["-status:open", true]);

      await click(chip);
      assert.dom(`${mode} input[value='exclude']`).isChecked();
      await fillIn(".filter-navigation-token__editor-input", "clo");
      await click(`${mode} input[value='include']`);
      assert.dom(".filter-navigation-token").doesNotHaveClass("--excluded");
      assert.dom(".filter-navigation-token__exclude-icon").doesNotExist();
      assert.dom(chip).hasText("closed");
      assert.deepEqual(this.changes.at(-1), ["status:closed", true]);
    });

    test("sort order has no exclusion option", async function (assert) {
      this.tips = [{ name: "order:" }, { name: "order:views" }];
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue=""
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      await click(".filter-navigation-builder__add");
      await click("[data-filter='order:']");
      assert.dom(".filter-navigation-token__match-mode").doesNotExist();
      await click(
        ".filter-navigation-token__editor .filter-navigation__tip-item"
      );
      assert.deepEqual(this.changes.at(-1), ["order:views", true]);
    });

    test("browses every sort preset and applies the matching value on Enter", async function (assert) {
      this.tips = [
        { name: "order:" },
        ...Array.from({ length: 20 }, (_, i) => ({ name: `order:sort-${i}` })),
        { name: "order:hot", description: "Trending right now" },
      ];
      await render(
        <template>
          <FilterNavigationBuilder
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );
      await click(".filter-navigation-builder__add");
      await click("[data-filter='order:']");
      assert.dom("[role='listbox'] [role='option']").exists({ count: 21 });

      const input = ".filter-navigation-token__editor-input";
      await fillIn(input, "trending right");
      await triggerKeyEvent(input, "keydown", "Enter");
      assert.deepEqual(this.changes.at(-1), ["order:hot", true]);

      await click(".filter-navigation-token__value");
      await fillIn(input, "custom-sort");
      await triggerKeyEvent(input, "keydown", "Enter");
      assert.deepEqual(this.changes.at(-1), ["order:custom-sort", true]);
    });

    test("back returns to the list of filters", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue=""
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      await click(".filter-navigation-builder__add");
      await click(
        ".filter-navigation-builder__menu .filter-navigation__tip-item[data-filter='status:']"
      );
      await click(".filter-navigation-token__editor-back");

      assert.dom(".filter-navigation-token__editor").doesNotExist();
      assert.dom(".filter-navigation-builder__menu-search").isFocused();
    });

    test("closing the menu before picking a value adds nothing", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue=""
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      await click(".filter-navigation-builder__add");
      await click(
        ".filter-navigation-builder__menu .filter-navigation__tip-item[data-filter='status:']"
      );
      await triggerKeyEvent(
        ".filter-navigation-token__editor-input",
        "keydown",
        "Escape"
      );

      assert.dom(".filter-navigation-token__editor").doesNotExist();
      assert.dom(".filter-navigation-token").doesNotExist();
      assert.deepEqual(this.changes, [], "nothing was submitted");
      assert.dom(".filter-navigation-builder__add").hasClass("btn-icon-text");
    });

    test("edit as text", async function (assert) {
      let editAsText = false;
      const onEditAsText = () => (editAsText = true);

      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="category:bugs status:open"
            @onChange={{this.onChange}}
            @onEditAsText={{onEditAsText}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      await click(".filter-navigation-builder__add");
      const button = ".filter-navigation-builder__edit-as-text";
      assert
        .dom(button)
        .hasAttribute("aria-label", "Edit as text")
        .hasClass("btn-icon");
      assert.dom(`${button} .d-icon-keyboard`).exists();
      await click(button);
      assert.true(editAsText);
    });

    test("chips use the icon supplied by their filter", async function (assert) {
      this.tips = [{ name: "score:", icon: "star" }];

      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="score:5 -score:2"
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
        </template>
      );

      assert.dom("[data-token='score:5'] .d-icon-star").exists();
      assert.dom("[data-token='-score:2'] .d-icon-star").exists();
    });

    test("in: chips pick per-value icons and fall back to box-archive", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="in:bookmarked in:pinned in:muted in:watching,tracking in:untagged in:new"
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
        </template>
      );

      assert.dom("[data-token='in:bookmarked'] .d-icon-bookmark").exists();
      assert.dom("[data-token='in:pinned'] .d-icon-thumbtack").exists();
      assert.dom("[data-token='in:muted'] .d-icon-bell-slash").exists();
      assert.dom("[data-token='in:watching,tracking'] .d-icon-bell").exists();
      assert.dom("[data-token='in:untagged'] .d-icon-tag").exists();
      assert.dom("[data-token='in:new'] .d-icon-box-archive").exists();
    });

    test("distinguishes created-by and user/users icons", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="created-by:alice user:bob users:carol"
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
        </template>
      );

      assert.dom("[data-token='created-by:alice'] .d-icon-user-pen").exists();
      assert.dom("[data-token='user:bob'] .d-icon-user").exists();
      assert.dom("[data-token='users:carol'] .d-icon-user").exists();
    });

    test("number and date filters get literal labels", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="likes-min:5 views-max:1 created-after:7 activity-before:0 latest-post-after:2026-01-15 created-before:soon"
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
        </template>
      );

      const label = (token) =>
        `.filter-navigation-token[data-token='${token}'] .filter-navigation-token__value`;

      assert.dom(label("likes-min:5")).hasText("5+ likes");
      assert.dom(label("views-max:1")).hasText("Up to 1 view");
      assert.dom(label("created-after:7")).hasText("Created last 7 days");
      assert.dom(label("activity-before:0")).hasText("No activity today");
      assert
        .dom(label("latest-post-after:2026-01-15"))
        .includesText("Posted since Jan 15, 2026");
      assert
        .dom(label("created-before:soon"))
        .hasText("soon", "unparseable values fall back to the raw value");
    });
    test("date filters take a number of days", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="created-after:7"
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      await click(
        ".filter-navigation-token[data-filter='created-after'] .filter-navigation-token__value"
      );

      assert
        .dom(".filter-navigation-token__relative-amount")
        .hasValue("7")
        .isFocused();
      await fillIn(".filter-navigation-token__relative-amount", "14");
      assert
        .dom(".filter-navigation-token__editor")
        .doesNotIncludeText("Created last 14 days");

      await triggerKeyEvent(
        ".filter-navigation-token__relative-amount",
        "keydown",
        "Enter"
      );
      assert.deepEqual(this.changes.at(-1), ["created-after:14", true]);
    });
    test("edits relative dates in calendar units and restores the saved unit", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="created-after:1w"
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      const chip = ".filter-navigation-token__value";
      const amount = ".filter-navigation-token__relative-amount";
      const unit = ".filter-navigation-token__relative-controls select";
      const apply = ".filter-navigation-token__relative-controls button";
      await click(chip);
      assert.dom(apply).hasClass("btn-default");
      assert.dom(amount).hasValue("1");
      assert.dom(unit).hasValue("w");
      assert.dom(`${unit} option:checked`).hasText("week ago");

      await fillIn(unit, "mo");
      await fillIn(amount, "2");
      await click(apply);
      assert.deepEqual(this.changes.at(-1), ["created-after:2mo", true]);

      await click(chip);
      assert.dom(unit).hasValue("mo");
      assert.dom(amount).hasValue("2");
      await fillIn(amount, "");
      assert.dom(apply).isDisabled();
      await fillIn(unit, "y");
      await fillIn(amount, "10000");
      assert.dom(apply).isDisabled();
      await fillIn(amount, "1");
      await triggerKeyEvent(amount, "keydown", "Enter");
      assert.dom(chip).hasText("Created last year");
      assert.deepEqual(this.changes.at(-1), ["created-after:1y", true]);
    });

    test("adds an excluded date and keeps its value when switched to include", async function (assert) {
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue=""
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      await click(".filter-navigation-builder__add");
      await click("[data-filter='created-after:']");
      await click(
        ".filter-navigation-token__match-mode input[value='exclude']"
      );
      const input = ".filter-navigation-token__relative-amount";
      await fillIn(input, "0");
      await triggerKeyEvent(input, "keydown", "Enter");
      assert.deepEqual(this.changes.at(-1), ["-created-after:0", true]);

      await click(".filter-navigation-token__value");
      await click(
        ".filter-navigation-token__match-mode input[value='include']"
      );
      assert.deepEqual(this.changes.at(-1), ["created-after:0", true]);
      await click(".filter-navigation-token__value");
      await fillIn(input, "2");
      await fillIn(".filter-navigation-token__relative-controls select", "w");
      await click(
        ".filter-navigation-token__match-mode input[value='exclude']"
      );
      assert.deepEqual(this.changes.at(-1), ["-created-after:2w", true]);
    });

    test("offers configured languages by name or code and merges their locale codes", async function (assert) {
      this.siteSettings.available_locales = [
        { value: "en", name: "English" },
        { value: "fr", name: "French (Français)" },
        { value: "pt_BR", name: "Portuguese (Brazil)" },
        { value: "es", name: "Spanish (Español)" },
      ];
      this.siteSettings.available_content_localization_locales = [
        { value: "en" },
        { value: "fr" },
        { value: "pt_BR" },
      ];
      this.tips = [
        {
          name: "locale:",
          type: "locale",
          chip_merge: { mode: "any" },
          delimiters: [{ name: "," }],
        },
      ];

      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue="locale:en"
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );

      const input = ".filter-navigation-token__editor-input";
      const row =
        ".filter-navigation-token__editor .filter-navigation__tip-item";
      await click(".filter-navigation-builder__add");
      await click("[data-filter='locale:']");
      assert.dom(row).exists({ count: 3 });
      assert
        .dom(".filter-navigation-token__editor")
        .doesNotIncludeText("Spanish");
      await fillIn(input, "francais");
      assert.dom(row).includesText("French");
      await click(row);
      assert.deepEqual(this.changes.at(-1), ["locale:en,fr", true]);

      await click(".filter-navigation-token__value");
      await fillIn(input, "en, portuguese (bra");
      await triggerKeyEvent(input, "keydown", "Enter");
      assert.deepEqual(this.changes.at(-1), ["locale:en,pt_BR", true]);
    });

    module("topic selection", function (topicHooks) {
      const input = ".filter-navigation-token__editor-input";
      const result =
        ".filter-navigation-token__editor .filter-navigation__tip-item";

      topicHooks.beforeEach(async function () {
        this.tips = [
          {
            name: "topic:",
            type: "text",
            chip_merge: { mode: "any" },
            delimiters: [{ name: "," }],
          },
        ];
        pretender.get("/search/query", ({ queryParams }) => {
          const topics =
            queryParams.term === "Roadmap, part two"
              ? [{ id: 27, title: "Roadmap, part two" }]
              : [];
          return response({ topics });
        });

        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="topic:12"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
            <DMenus />
          </template>
        );
      });

      test("finds topics by title and adds the selected ID to the filter", async function (assert) {
        await click(".filter-navigation-builder__add");
        await click("[data-filter='topic:']");
        await fillIn(input, "Roadmap, part two");
        await waitUntil(() => findAll(result).length === 1);
        assert
          .dom(result)
          .includesText("Roadmap, part two")
          .includesText("#27");
        await click(result);
        assert.deepEqual(this.changes.at(-1), ["topic:12,27", true]);

        await click(".filter-navigation-token__value");
        await fillIn(input, "41, Roadmap, part two");
        await waitUntil(() => findAll(result).length === 1);
        await triggerKeyEvent(input, "keydown", "ArrowDown");
        await triggerKeyEvent(input, "keydown", "Enter");
        assert.deepEqual(this.changes.at(-1), ["topic:41,27", true]);
      });

      test("Enter waits for the current topic search and discards a superseded one", async function (assert) {
        await click(".filter-navigation-token__value");
        const lookup = sinon.stub(FilterSuggestions, "getEditorSuggestions");
        const first = Promise.withResolvers();
        const second = Promise.withResolvers();
        lookup.withArgs("topic", "first").returns(first.promise);
        lookup.withArgs("topic", "second").returns(second.promise);

        await fillIn(input, "first");
        await triggerKeyEvent(input, "keydown", "Enter");
        await fillIn(input, "second");
        await triggerKeyEvent(input, "keydown", "Enter");

        first.resolve([{ name: "topic:31", term: "First result" }]);
        await Promise.resolve();
        assert.deepEqual(this.changes, []);
        second.resolve([{ name: "topic:42", term: "Second result" }]);
        await waitUntil(() => this.changes.length);
        assert.deepEqual(this.changes, [["topic:42", true]]);
        assert.strictEqual(lookup.callCount, 2);
      });

      test("accepts IDs directly and keeps an unmatched title out of the query", async function (assert) {
        await click(".filter-navigation-token__value");
        await fillIn(input, "missing topic");
        await waitUntil(
          () =>
            findAll(".filter-navigation-token__editor [role='status']").length >
            0
        );
        await triggerKeyEvent(input, "keydown", "Enter");
        assert.dom(input).hasValue("missing topic");
        assert.dom("[data-token='topic:12']").exists();

        await fillIn(input, "41, 53");
        await triggerKeyEvent(input, "keydown", "Enter");
        assert.deepEqual(this.changes.at(-1), ["topic:41,53", true]);
      });
    });

    module("tag matching", function (tagHooks) {
      const input = ".filter-navigation-token__editor-input";

      async function addTag() {
        await click(".filter-navigation-builder__add");
        await click("[data-filter='tag:']");
      }

      async function enterTag(value) {
        await fillIn(input, value);
        await triggerKeyEvent(input, "keydown", "Enter");
      }

      tagHooks.beforeEach(async function () {
        this.tips = [
          {
            name: "tag:",
            chip_merge: { mode: "all" },
            alias: "tags:",
            type: "tag",
            delimiters: [{ name: "+" }, { name: "," }],
          },
        ];
        pretender.get("/tags/filter/search.json", ({ queryParams }) =>
          response({
            results: ["bug", "mobile"]
              .filter((name) => name.startsWith(queryParams.q))
              .map((name) => ({ name, count: 1 })),
          })
        );
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="tag:bug status:open -tag:spam"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
            <DMenus />
          </template>
        );
      });

      test("uses the existing comma and plus suggestions to build a multi-tag chip", async function (assert) {
        await click("[data-token='tag:bug'] .filter-navigation-token__value");
        const suggestions =
          ".filter-navigation-token__editor .filter-navigation__tip-name";
        const byName = (name) =>
          findAll(suggestions).find(
            (element) => element.textContent.trim() === name
          );
        assert.dom(byName("bug+")).exists("offers the match-all delimiter");
        await click(byName("bug,"));
        assert.dom(input).hasValue("bug,", "the comma continues the list");
        await fillIn(input, "bug, mob");
        await waitUntil(() => byName("mobile"));
        await click(byName("mobile"));
        assert.deepEqual(
          this.changes.at(-1),
          ["tag:bug,mobile status:open -tag:spam", true],
          "completes the second tag after a space"
        );

        await addTag();
        await enterTag("desktop");
        assert.deepEqual(
          this.changes.at(-1),
          ["tag:bug,mobile,desktop status:open -tag:spam", true],
          "adding to a match-any chip keeps its operator"
        );
      });

      test("reopening a multi-tag chip offers both continuations and skips the already applied result", async function (assert) {
        await addTag();
        await enterTag("mobile");
        await click(
          "[data-token='tag:bug+mobile'] .filter-navigation-token__value"
        );

        const names = () =>
          findAll(
            ".filter-navigation-token__editor .filter-navigation__tip-name"
          ).map((element) => element.textContent.trim());
        assert.deepEqual(names(), ["bug+mobile+", "bug,mobile,"]);

        await fillIn(input, "bug+mob");
        await waitUntil(() => names().includes("mobile"));
        assert
          .dom(".filter-navigation-token__editor .filter-navigation__tip-count")
          .hasText("1");
      });

      test("Enter finishes a delimiter change without adding another tag", async function (assert) {
        await addTag();
        await enterTag("mobile");
        await click(
          "[data-token='tag:bug+mobile'] .filter-navigation-token__value"
        );
        const any = findAll(".filter-navigation__tip-name").find(
          (el) => el.textContent.trim() === "bug,mobile,"
        );
        await click(any);
        await triggerKeyEvent(input, "keydown", "Enter");
        assert.deepEqual(this.changes.at(-1), [
          "tag:bug,mobile status:open -tag:spam",
          true,
        ]);
      });

      test("merges exclusions separately and ignores a repeated tag", async function (assert) {
        await addTag();
        await click(
          ".filter-navigation-token__match-mode input[value='exclude']"
        );
        await enterTag("junk");
        await addTag();
        await click(
          ".filter-navigation-token__match-mode input[value='exclude']"
        );
        await enterTag("SPAM");
        assert.deepEqual(
          this.changes.at(-1),
          ["tag:bug status:open -tag:spam,junk", true],
          "keeps included tags separate and each exclusion once"
        );
      });
    });

    test("adding creators merges users and keeps group exclusions in their own chip", async function (assert) {
      this.tips = [
        {
          name: "created-by:",
          type: "username_group_list",
          chip_merge: { mode: "same_type" },
        },
      ];
      pretender.get("/u/search/users.json", () =>
        response({ users: [{ username: "alice" }, { username: "jules" }] })
      );
      pretender.get("/groups/search.json", () =>
        response([{ name: "editors" }])
      );
      await render(
        <template>
          <FilterNavigationBuilder
            @initialInputValue=""
            @onChange={{this.onChange}}
            @tips={{this.tips}}
          />
          <DMenus />
        </template>
      );
      const rows =
        ".filter-navigation-token__editor .filter-navigation__tip-item";
      for (const name of ["alice", "editors", "jules"]) {
        await click(".filter-navigation-builder__add");
        await click("[data-filter='created-by:']");
        await click(
          ".filter-navigation-token__match-mode input[value='exclude']"
        );
        const row = await waitUntil(() =>
          findAll(rows).find(
            (item) =>
              item
                .querySelector(".filter-navigation__tip-name")
                ?.textContent.trim() === name
          )
        );
        await click(row);
      }
      assert.deepEqual(this.changes.at(-1), [
        "-created-by:alice,jules -created-by:editors",
        true,
      ]);
    });

    module("category subcategories", function (nestedHooks) {
      nestedHooks.beforeEach(function () {
        const store = this.owner.lookup("service:store");
        const site = this.owner.lookup("service:site");
        site.categories = [
          store.createRecord("category", { id: 1, name: "Bugs", slug: "bugs" }),
          store.createRecord("category", {
            id: 2,
            name: "UX bugs",
            slug: "ux-bugs",
            parent_category_id: 1,
          }),
          store.createRecord("category", {
            id: 3,
            name: "Perf bugs",
            slug: "perf-bugs",
            parent_category_id: 1,
          }),
          store.createRecord("category", {
            id: 4,
            name: "Ideas",
            slug: "ideas",
          }),
        ];
        this.tips = [
          {
            name: "category:",
            type: "category",
            priority: 1,
            chip_merge: { mode: "any" },
            delimiters: [{ name: "," }],
          },
        ];
      });

      test("changing subcategory scope in a merged chip only affects the selected category", async function (assert) {
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="category:ideas,bugs"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
            <DMenus />
          </template>
        );
        await click(
          "[data-token='category:ideas,bugs'] .filter-navigation-token__value"
        );
        await click(
          ".filter-navigation-token__editor .--exclude-subcategories"
        );
        assert.deepEqual(this.changes.at(-1), [
          "category:ideas =category:bugs",
          true,
        ]);
      });

      test("an excluded-subcategories filter reads as only", async function (assert) {
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="=category:bugs"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
          </template>
        );

        const chip = ".filter-navigation-token[data-token='=category:bugs']";
        assert
          .dom(`${chip} .filter-navigation-token__value`)
          .hasText("Bugs only");
        assert
          .dom(`${chip} a`)
          .doesNotExist("badges never link away from the filter");
        assert.dom(`${chip} .filter-navigation-token__prefix`).doesNotExist();
      });

      test("an exclude subcategories option sits under the parent", async function (assert) {
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="-category:ideas"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
            <DMenus />
          </template>
        );

        await click(
          ".filter-navigation-token[data-filter='category'] .filter-navigation-token__value"
        );

        const items = [
          ...document.querySelectorAll(
            ".filter-navigation-token__editor .filter-navigation__tip-item"
          ),
        ];
        const bugsIndex = items.findIndex(
          (el) => el.textContent.trim() === "Bugs"
        );
        assert
          .dom(items[bugsIndex + 1])
          .hasClass("--exclude-subcategories")
          .hasClass("--level-1")
          .hasText("This category only");
        assert
          .dom(".filter-navigation__tip-item.--exclude-subcategories")
          .exists({ count: 1 }, "only categories with subcategories get one");
        assert
          .dom(".filter-navigation-token__editor a[href]")
          .doesNotExist("picker rows never link to category pages");

        await click(items[bugsIndex + 1]);
        assert.deepEqual(
          this.changes.at(-1),
          ["-=category:bugs", true],
          "keeps the exclude prefix and limits to the parent"
        );

        const chip = ".filter-navigation-token__value";
        assert.dom(".filter-navigation-token").hasClass("--excluded");
        assert.dom(".filter-navigation-token__exclude-icon").exists();
        assert.dom(chip).hasText("Bugs only");
        assert
          .dom(`${chip} .badge-category__name`)
          .hasText("Bugs", "keeps the category badge when excluded");
        await click(chip);
        await click(
          ".filter-navigation-token__match-mode input[value='include']"
        );
        assert.dom(".filter-navigation-token").doesNotHaveClass("--excluded");
        assert.dom(chip).hasText("Bugs only");
        assert.deepEqual(this.changes.at(-1), ["=category:bugs", true]);
      });

      test("picking the parent includes subcategories again", async function (assert) {
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="=category:bugs"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
            <DMenus />
          </template>
        );

        await click(
          ".filter-navigation-token[data-filter='category'] .filter-navigation-token__value"
        );
        const bugs = [
          ...document.querySelectorAll(
            ".filter-navigation-token__editor .filter-navigation__tip-item"
          ),
        ].find((el) => el.textContent.trim() === "Bugs");
        await click(bugs);

        assert.deepEqual(this.changes.at(-1), ["category:bugs", true]);
      });

      test("picking a subcategory filters to just that subcategory", async function (assert) {
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="category:ideas"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
            <DMenus />
          </template>
        );

        await click(
          ".filter-navigation-token[data-filter='category'] .filter-navigation-token__value"
        );

        const items = [
          ...document.querySelectorAll(
            ".filter-navigation-token__editor .filter-navigation__tip-item"
          ),
        ];
        const uxIndex = items.findIndex((el) =>
          el.textContent.includes("UX bugs")
        );
        assert
          .dom(items[uxIndex - 2])
          .hasText("Bugs", "subcategories follow their parent");
        assert.dom(items[uxIndex]).hasClass("--level-1", "and are indented");

        await click(items[uxIndex]);
        assert.deepEqual(
          this.changes.at(-1),
          ["category:bugs:ux-bugs", true],
          "the parent path keeps the slug unambiguous"
        );
      });

      test("a subcategory chip shows the subcategory", async function (assert) {
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="category:bugs:ux-bugs"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
          </template>
        );

        const chip = ".filter-navigation-token[data-filter='category']";
        assert
          .dom(`${chip} .filter-navigation-token__value`)
          .includesText("UX bugs");
      });
      test("categories covered by another filter are not offered again", async function (assert) {
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="category:bugs"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
            <DMenus />
          </template>
        );

        await click(".filter-navigation-builder__add");
        await click(
          ".filter-navigation-builder__menu .filter-navigation__tip-item[data-filter='category:']"
        );

        const names = () =>
          [
            ...document.querySelectorAll(
              ".filter-navigation-token__editor .filter-navigation__tip-item"
            ),
          ].map((el) => el.textContent.trim());

        assert.deepEqual(
          names(),
          ["Ideas"],
          "Bugs and its subcategories are already included"
        );

        await click(
          ".filter-navigation-token__match-mode input[value='exclude']"
        );
        assert.true(
          names().includes("UX bugs"),
          "can exclude a covered subcategory"
        );
      });

      test("an only filter still offers its subcategories", async function (assert) {
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="=category:bugs"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
            <DMenus />
          </template>
        );

        await click(".filter-navigation-builder__add");
        await click(
          ".filter-navigation-builder__menu .filter-navigation__tip-item[data-filter='category:']"
        );

        assert
          .dom(".filter-navigation-token__editor .filter-navigation__tip-item")
          .exists(
            { count: 5 },
            "Bugs, its exclude row, both subcategories and Ideas"
          );
      });

      test("exclude filters can still pick covered subcategories", async function (assert) {
        await render(
          <template>
            <FilterNavigationBuilder
              @initialInputValue="category:bugs -category:ideas"
              @onChange={{this.onChange}}
              @tips={{this.tips}}
            />
            <DMenus />
          </template>
        );

        await click(
          ".filter-navigation-token[data-token='-category:ideas'] .filter-navigation-token__value"
        );

        const uxBugs = [
          ...document.querySelectorAll(
            ".filter-navigation-token__editor .filter-navigation__tip-item"
          ),
        ].find((el) => el.textContent.trim() === "UX bugs");
        assert.dom(uxBugs).exists();

        await click(uxBugs);
        assert.deepEqual(this.changes.at(-1), [
          "category:bugs -category:bugs:ux-bugs",
          true,
        ]);
      });
    });
  }
);
