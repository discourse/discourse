import { tracked } from "@glimmer/tracking";
import { click, findAll, render, triggerKeyEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { MIGRATED_SELECT_KIT_MODULES } from "discourse/lib/select-kit-modify-class-deprecation";
import { serializeTags } from "discourse/lib/serialize-tags";
import MiniTagChooser from "discourse/select-kit/components/mini-tag-chooser";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import DeprecationCounter from "discourse/tests/helpers/deprecation-counter";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

/** Whether a logged deprecation with this id links to the upgrade topic on Meta. */
function linksUpgradeTopic(id) {
  // eslint-disable-next-line no-console
  return console.warn
    .getCalls()
    .some(
      ({ args }) =>
        String(args[0]).includes(`[deprecation id: ${id}]`) &&
        String(args[0]).includes(
          "[info: https://meta.discourse.org/t/-/420984]"
        )
    );
}

module(
  "Integration | Component | SelectKit | MiniTagChooser",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.subject = selectKit();
    });

    test("displays tags", async function (assert) {
      this.value = [
        { id: "foo", name: "foo", slug: "foo" },
        { id: "bar", name: "bar", slug: "bar" },
      ];

      await render(
        <template><MiniTagChooser @value={{this.value}} /></template>
      );

      assert.strictEqual(this.subject.header().value(), "foo,bar");
    });

    test("forwards prioritizeRecentTags to the server when the option is enabled", async function (assert) {
      this.siteSettings.prioritize_recently_used_tags = true;
      let capturedParams;
      pretender.get("/tags/filter/search", (request) => {
        capturedParams = request.queryParams;
        return response({ results: [] });
      });

      await render(
        <template>
          <MiniTagChooser @options={{hash prioritizeRecentTags=true}} />
        </template>
      );
      await this.subject.expand();

      assert.strictEqual(
        capturedParams.prioritizeRecentTags,
        "true",
        "the option is registered and forwarded as a request param"
      );
    });

    test("keeps the tag matching the filter first when sorting alphabetically", async function (assert) {
      this.siteSettings.tags_sort_alphabetically = true;
      pretender.get("/tags/filter/search", () =>
        response({
          results: [
            { id: 1, name: "rock", count: 1 },
            { id: 2, name: "alpha-rock", count: 5 },
          ],
        })
      );

      await render(<template><MiniTagChooser /></template>);
      await this.subject.expand();
      await this.subject.fillInFilter("rock");

      assert.deepEqual(
        findAll(".select-kit-row").map((el) => el.dataset.name),
        ["rock", "alpha-rock"],
        "the exact match stays first, as the server ranks it"
      );
    });

    test("keeps the server's recent-first order when tags_sort_alphabetically is enabled", async function (assert) {
      this.siteSettings.tags_sort_alphabetically = true;
      this.siteSettings.prioritize_recently_used_tags = true;
      pretender.get("/tags/filter/search", () =>
        response({
          results: [
            { id: "z-recent", name: "z-recent", count: 1 },
            { id: "a-popular", name: "a-popular", count: 100 },
          ],
        })
      );

      await render(
        <template>
          <MiniTagChooser @options={{hash prioritizeRecentTags=true}} />
        </template>
      );
      await this.subject.expand();

      assert.deepEqual(
        findAll(".select-kit-row").map((el) => el.dataset.value),
        ["z-recent", "a-popular"],
        "the recently used tag stays first instead of being sorted alphabetically"
      );
    });

    test("still sorts alphabetically once a filter term is typed", async function (assert) {
      this.siteSettings.tags_sort_alphabetically = true;
      this.siteSettings.prioritize_recently_used_tags = true;
      pretender.get("/tags/filter/search", () =>
        response({
          results: [
            { id: "z-recent", name: "z-recent", count: 1 },
            { id: "a-popular", name: "a-popular", count: 100 },
          ],
        })
      );

      await render(
        <template>
          <MiniTagChooser @options={{hash prioritizeRecentTags=true}} />
        </template>
      );
      await this.subject.expand();
      await this.subject.fillInFilter("recent");

      assert.deepEqual(
        findAll(".select-kit-row").map((el) => el.dataset.value),
        ["a-popular", "z-recent"],
        "recent-first ordering does not leak into the filtered view"
      );
    });

    test("create a tag", async function (assert) {
      const value = tracked([
        { id: "foo", name: "foo", slug: "foo" },
        { id: "bar", name: "bar", slug: "bar" },
      ]);
      const onChange = (newValue) => (value.value = newValue);

      await render(
        <template>
          <MiniTagChooser @onChange={{onChange}} @value={{value.value}} />
        </template>
      );

      assert.strictEqual(this.subject.header().value(), "foo,bar");

      await this.subject.expand();
      await this.subject.fillInFilter("mon");
      assert.deepEqual(
        findAll(".select-kit-row").map((el) => el.textContent.trim()),
        ["monkey x1", "gazelle x2", "dog x3", "cat x4"]
      );
      await this.subject.fillInFilter("key");
      assert.deepEqual(
        findAll(".select-kit-row").map((el) => el.textContent.trim()),
        ["monkey x1", "gazelle x2", "dog x3", "cat x4"]
      );
      await this.subject.selectRowByName("monkey");

      assert.strictEqual(this.subject.header().name(), "foo,bar,monkey");
    });

    test("navigating results with arrow keys after filtering", async function (assert) {
      await render(
        <template><MiniTagChooser @options={{hash allowAny=true}} /></template>
      );

      await this.subject.expand();
      await this.subject.fillInFilter("mon");

      assert.strictEqual(
        this.subject.highlightedRow().name(),
        "mon",
        "the create-tag row is highlighted after filtering"
      );

      await this.subject.keyboard("down");

      assert.strictEqual(
        this.subject.highlightedRow().name(),
        "monkey",
        "a single down arrow press highlights the next row"
      );

      await this.subject.keyboard("up");

      assert.strictEqual(
        this.subject.highlightedRow().name(),
        "mon",
        "a single up arrow press highlights the previous row"
      );
    });

    test("max_tags_per_topic", async function (assert) {
      this.value = [
        { id: "foo", name: "foo", slug: "foo" },
        { id: "bar", name: "bar", slug: "bar" },
      ];
      this.siteSettings.max_tags_per_topic = 2;

      await render(
        <template><MiniTagChooser @value={{this.value}} /></template>
      );

      assert.strictEqual(this.subject.header().value(), "foo,bar");

      await this.subject.expand();
      await this.subject.fillInFilter("baz");
      await this.subject.selectRowByName("monkey");

      assert.dom(".select-kit-error").hasText(
        i18n("select_kit.max_content_reached", {
          count: this.siteSettings.max_tags_per_topic,
        })
      );
    });

    test("disables search and shows limit when max_tags_per_topic is zero", async function (assert) {
      this.value = [
        { id: "cat", name: "cat", slug: "cat" },
        { id: "kit", name: "kit", slug: "kit" },
      ];
      this.siteSettings.max_tags_per_topic = 0;

      await render(
        <template><MiniTagChooser @value={{this.value}} /></template>
      );

      assert.strictEqual(this.subject.header().value(), "cat,kit");
      await this.subject.expand();

      assert.dom(".select-kit-error").hasText(
        i18n("select_kit.max_content_reached", {
          count: 0,
        })
      );
      await this.subject.fillInFilter("dawg");
      assert
        .dom(".select-kit-collection .select-kit-row")
        .doesNotExist("doesn't show any options");
    });

    test("required_tag_group", async function (assert) {
      const value = tracked([
        { id: "foo", name: "foo", slug: "foo" },
        { id: "bar", name: "bar", slug: "bar" },
      ]);
      const onChange = (newValue) => (value.value = newValue);

      await render(
        <template>
          <MiniTagChooser
            @onChange={{onChange}}
            @options={{hash categoryId=1}}
            @value={{value.value}}
          />
        </template>
      );

      assert.strictEqual(this.subject.header().value(), "foo,bar");

      await this.subject.expand();

      assert.dom("input[name=filter-input-search]").hasAttribute(
        "placeholder",
        i18n("tagging.choose_for_topic_required_group", {
          count: 1,
          name: "monkey group",
        })
      );

      await this.subject.selectRowByName("monkey");

      assert
        .dom("input[name=filter-input-search]")
        .hasAttribute("placeholder", i18n("select_kit.filter_placeholder"));
    });

    test("creating a tag using invalid character", async function (assert) {
      await render(
        <template><MiniTagChooser @options={{hash allowAny=true}} /></template>
      );
      await this.subject.expand();
      await this.subject.fillInFilter("#");

      assert.dom(".select-kit-error").doesNotExist("doesn't show any error");
      assert
        .dom(".select-kit-row[data-value='#']")
        .doesNotExist("doesn't allow to create this tag");

      await this.subject.fillInFilter("test");

      assert.strictEqual(this.subject.filter().value(), "#test");
      assert
        .dom(".select-kit-row[data-value='test']")
        .exists("filters out the invalid char from the suggested tag");
    });

    test("creating a tag over the length limit", async function (assert) {
      this.siteSettings.max_tag_length = 1;
      await render(
        <template><MiniTagChooser @options={{hash allowAny=true}} /></template>
      );
      await this.subject.expand();
      await this.subject.fillInFilter("foo");

      assert
        .dom(".select-kit-row[data-value='f']")
        .exists("forces the max length of the tag");
    });

    test("values in hiddenFromPreview will not display in preview", async function (assert) {
      this.value = [
        { id: 1, name: "foo", slug: "foo" },
        { id: 2, name: "bar", slug: "bar" },
      ];
      this.hiddenValues = [{ id: 1, name: "foo", slug: "foo" }];

      await render(
        <template>
          <MiniTagChooser
            @options={{hash allowAny=true hiddenValues=this.hiddenValues}}
            @value={{this.value}}
          />
        </template>
      );
      assert.dom(".formatted-selection").hasText("bar");

      await this.subject.expand();
      assert.deepEqual(
        findAll(".selected-content .selected-choice").map((el) =>
          el.textContent.trim()
        ),
        ["bar"]
      );
    });
  }
);

module(
  "Integration | Component | select-kit/mini-tag-chooser useHeaderFilter=true",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.subject = selectKit();
    });

    test("displays tags and filter in header", async function (assert) {
      const value = tracked([
        { id: 10, name: "apple", slug: "apple" },
        { id: 11, name: "orange", slug: "orange" },
        { id: 12, name: "potato", slug: "potato" },
      ]);
      const onChange = (newValue) => (value.value = newValue);

      await render(
        <template>
          <MiniTagChooser
            @onChange={{onChange}}
            @options={{hash filterable=true useHeaderFilter=true}}
            @value={{value.value}}
          />
        </template>
      );

      assert.strictEqual(this.subject.header().name(), "apple,orange,potato");

      assert.dom(".select-kit-header--filter").exists();
      assert.dom(".select-kit-header button[data-name='apple']").exists();
      assert.dom(".select-kit-header button[data-name='orange']").exists();
      assert.dom(".select-kit-header button[data-name='potato']").exists();

      const filterInput = ".select-kit-header .filter-input";
      await triggerKeyEvent(".select-kit-header", "keydown", 77);

      assert.dom(filterInput).isFocused();
      assert.dom(filterInput).hasValue("m");

      await this.subject.emptyFilter();

      await triggerKeyEvent(filterInput, "keydown", "ArrowDown");
      await triggerKeyEvent(filterInput, "keydown", "Enter");

      assert.dom(".select-kit-header button[data-name='monkey']").exists();

      await triggerKeyEvent(filterInput, "keydown", "Backspace");

      assert
        .dom(".select-kit-header button[data-name='monkey']")
        .doesNotExist();

      await this.subject.fillInFilter("foo");
      await triggerKeyEvent(filterInput, "keydown", "Backspace");

      assert.dom(".select-kit-header button[data-name='potato']").exists();
    });

    test("removing a tag does not display the dropdown", async function (assert) {
      const value = tracked([
        { id: 10, name: "apple", slug: "apple" },
        { id: 11, name: "orange", slug: "orange" },
        { id: 12, name: "potato", slug: "potato" },
      ]);
      const onChange = (newValue) => (value.value = newValue);

      await render(
        <template>
          <MiniTagChooser
            @onChange={{onChange}}
            @options={{hash filterable=true useHeaderFilter=true}}
            @value={{value.value}}
          />
        </template>
      );

      assert.strictEqual(this.subject.header().name(), "apple,orange,potato");

      await click(".select-kit-header button[data-name='apple']");

      assert.dom(".select-kit-collection").doesNotExist();
      assert.dom(".select-kit-header button[data-name='apple']").doesNotExist();
      assert.strictEqual(this.subject.header().name(), "orange,potato");

      assert
        .dom(".select-kit-header .filter-input")
        .hasAttribute(
          "placeholder",
          "",
          "Placeholder is empty when there is a selection"
        );

      await click(".select-kit-header button[data-name='orange']");
      await click(".select-kit-header button[data-name='potato']");

      assert
        .dom(".select-kit-header .filter-input")
        .hasAttribute(
          "placeholder",
          "Search…",
          "Placeholder is back to default when there is no selection"
        );
    });
  }
);

module(
  "Integration | Component | SelectKit | MiniTagChooser held names",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.subject = selectKit();
    });

    test("several name-only tags from a draft stay distinct", async function (assert) {
      this.value = [{ name: "alpha" }, { name: "beta" }];

      await render(
        <template><MiniTagChooser @value={{this.value}} /></template>
      );

      assert.strictEqual(
        this.subject.header().name(),
        "alpha,beta",
        "both new tags show, not the first twice"
      );
    });

    test("a held tag named 5 is never sent as tag id 5", async function (assert) {
      let emitted;
      this.value = ["5"];
      this.onChange = (tags) => (emitted = tags);

      await render(
        <template>
          <MiniTagChooser @onChange={{this.onChange}} @value={{this.value}} />
        </template>
      );
      await this.subject.expand();
      await this.subject.selectRowByName("monkey");

      const serialized = serializeTags(emitted);
      assert.deepEqual(
        serialized[0],
        { name: "5" },
        `the held name stays a name: ${JSON.stringify(serialized)}`
      );
    });
  }
);

module(
  "Integration | Component | SelectKit | legacy render notice",
  function (hooks) {
    setupRenderingTest(hooks);

    const ID = "discourse.legacy-select.select-kit-render";

    hooks.beforeEach(function () {
      disableRaiseOnDeprecation();
      this.warnStub = sinon.stub(console, "warn");
      this.counterStub = sinon.stub(
        DeprecationCounter.prototype,
        "incrementCount"
      );
      this.shippedMigrated = [...MIGRATED_SELECT_KIT_MODULES];
      MIGRATED_SELECT_KIT_MODULES.clear();
      this.siteSettings.enable_new_select_controls = true;
    });

    hooks.afterEach(function () {
      MIGRATED_SELECT_KIT_MODULES.clear();
      this.shippedMigrated.forEach((path) =>
        MIGRATED_SELECT_KIT_MODULES.add(path)
      );
      enableRaiseOnDeprecation();
    });

    const reports = (stub) =>
      stub.getCalls().filter((call) => call.args[0] === ID).length;

    test("a legacy render of a migrated family is reported once", async function (assert) {
      MIGRATED_SELECT_KIT_MODULES.add("mini-tag-chooser");

      await render(
        <template>
          <MiniTagChooser @value={{(array)}} />
          <MiniTagChooser @value={{(array)}} />
        </template>
      );

      assert.strictEqual(
        reports(this.counterStub),
        1,
        "once per class and source"
      );
      assert.true(linksUpgradeTopic(ID), "links to the upgrade topic");
    });

    test("each class is reported on its own", async function (assert) {
      MIGRATED_SELECT_KIT_MODULES.add("mini-tag-chooser");
      class ThirdPartyChooser extends MiniTagChooser {}

      await render(
        <template>
          <MiniTagChooser @value={{(array)}} />
          <ThirdPartyChooser @value={{(array)}} />
          <ThirdPartyChooser @value={{(array)}} />
        </template>
      );

      assert.strictEqual(reports(this.counterStub), 2);
    });

    test("nothing is reported with the flag off", async function (assert) {
      MIGRATED_SELECT_KIT_MODULES.add("mini-tag-chooser");
      this.siteSettings.enable_new_select_controls = false;

      await render(<template><MiniTagChooser @value={{(array)}} /></template>);

      assert.strictEqual(reports(this.counterStub), 0);
    });

    test("a family that has not migrated is not reported", async function (assert) {
      await render(<template><MiniTagChooser @value={{(array)}} /></template>);

      assert.strictEqual(reports(this.counterStub), 0);
    });

    test("a subclass of a migrated component is reported", async function (assert) {
      MIGRATED_SELECT_KIT_MODULES.add("mini-tag-chooser");
      class ThirdPartyChooser extends MiniTagChooser {}

      await render(
        <template><ThirdPartyChooser @value={{(array)}} /></template>
      );

      assert.strictEqual(reports(this.counterStub), 1);
    });
  }
);
