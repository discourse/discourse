import { tracked } from "@glimmer/tracking";
import { find, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import MultiSelect from "discourse/select-kit/components/multi-select";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { paste } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const DEFAULT_CONTENT = [
  { id: 1, name: "foo" },
  { id: 2, name: "bar" },
  { id: 3, name: "baz" },
];

const setDefaultState = (ctx, options) => {
  const properties = Object.assign(
    {
      content: DEFAULT_CONTENT,
      value: null,
    },
    options || {}
  );
  ctx.setProperties(properties);
};

module("Integration | Component | SelectKit | MultiSelect", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.subject = selectKit();
  });

  test("content", async function (assert) {
    setDefaultState(this);

    await render(
      <template>
        <MultiSelect @content={{this.content}} @value={{this.value}} />
      </template>
    );

    await this.subject.expand();

    const content = this.subject.displayedContent();
    assert.strictEqual(content.length, 3, "shows rows");
    assert.strictEqual(
      content[0].name,
      this.content[0].name,
      "has the correct name"
    );
    assert.strictEqual(
      content[0].id,
      this.content[0].id.toString(),
      "has the correct value"
    );
    assert.strictEqual(
      this.subject.header().value(),
      null,
      "doesn't set a value from the content"
    );
  });

  test("maximum=1", async function (assert) {
    setDefaultState(this);
    const value = tracked(null);
    const onChange = (newValue) => (value.value = newValue);

    await render(
      <template>
        <MultiSelect
          @content={{this.content}}
          @onChange={{onChange}}
          @options={{hash maximum=1}}
          @value={{value.value}}
        />
      </template>
    );

    await this.subject.expand();
    await this.subject.selectRowByValue(1);

    assert.false(this.subject.isExpanded(), "closes the dropdown");

    await this.subject.expand();
    await this.subject.deselectItemByValue(1);

    assert.true(
      this.subject.isExpanded(),
      "doesn't close the dropdown when no selection has been made"
    );
  });

  test("maximum=2", async function (assert) {
    setDefaultState(this);
    const value = tracked(null);
    const onChange = (newValue) => (value.value = newValue);

    await render(
      <template>
        <MultiSelect
          @content={{this.content}}
          @onChange={{onChange}}
          @options={{hash maximum=2}}
          @value={{value.value}}
        />
      </template>
    );

    await this.subject.expand();
    await this.subject.selectRowByValue(1);

    assert.true(this.subject.isExpanded(), "doesn't close the dropdown");
  });

  module("focus", function (focusHooks) {
    focusHooks.beforeEach(async function () {
      setDefaultState(this);
      const value = tracked(null);
      const onChange = (newValue) => (value.value = newValue);

      await render(
        <template>
          <MultiSelect
            @content={{this.content}}
            @onChange={{onChange}}
            @value={{value.value}}
          />
          <input class="other-input" />
        </template>
      );
    });

    test("keeps focus in another input after selecting a row", async function (assert) {
      await this.subject.expand();
      find(".filter-input").addEventListener(
        "focus",
        () => find(".other-input").focus(),
        { once: true }
      );
      await this.subject.selectRowByValue(1);

      assert.dom(".other-input").isFocused();
    });

    test("leaves focus on the page when a click outside closes the menu", async function (assert) {
      await this.subject.expand();
      find(".filter-input").addEventListener(
        "focus",
        ({ target }) => {
          target.blur();
          document.body.click();
        },
        { once: true }
      );
      await this.subject.selectRowByValue(1);

      assert.false(this.subject.isExpanded());
      assert.strictEqual(document.activeElement, document.body);
    });

    test("keeps focus outside when dismissed immediately after opening", async function (assert) {
      const input = find(".other-input");
      find(".select-kit-header").click();
      assert.true(find(".select-kit").open);
      input.focus();
      input.click();
      await settled();

      assert.false(this.subject.isExpanded());
      assert.dom(input).isFocused();
    });

    test("keeps focus when returning to the original input", async function (assert) {
      const input = find(".other-input");
      let focused;
      input.focus();
      find(".select-kit").addEventListener(
        "focusin",
        ({ target }) => {
          focused = target;
          input.focus();
        },
        { once: true }
      );
      await this.subject.expand();

      assert.strictEqual(focused, find(".filter-input"));
      assert.true(this.subject.isExpanded());
      assert.dom(input).isFocused();
    });
  });

  test("pasting", async function (assert) {
    setDefaultState(this);
    const value = tracked(null);
    const onChange = (newValue) => (value.value = newValue);

    await render(
      <template>
        <MultiSelect
          @content={{this.content}}
          @onChange={{onChange}}
          @options={{hash maximum=2}}
          @value={{value.value}}
        />
      </template>
    );

    await this.subject.expand();
    await paste(".filter-input", "foo|bar");

    assert.strictEqual(this.subject.header().value(), "1,2");
  });

  test("no value property with no content", async function (assert) {
    setDefaultState(this);

    await render(<template><MultiSelect @valueProperty={{null}} /></template>);
    await this.subject.expand();

    assert
      .dom(".selected-content")
      .doesNotExist("doesn't render an empty content div");
  });

  test("useHeaderSelectedCount=true", async function (assert) {
    setDefaultState(this);
    const value = tracked([1, 2]);
    const onChange = (newValue) => (value.value = newValue);

    await render(
      <template>
        <MultiSelect
          @content={{this.content}}
          @onChange={{onChange}}
          @options={{hash useHeaderSelectedCount=true}}
          @value={{value.value}}
        />
      </template>
    );

    assert
      .dom(".multi-select-header__selected-count")
      .hasText("2", "shows the number of selected items in the header");

    await this.subject.expand();
    await this.subject.selectRowByValue(3);

    assert
      .dom(".multi-select-header__selected-count")
      .hasText("3", "updates the count when the selection changes");
  });

  test("useHeaderSelectedCount=true with no selection", async function (assert) {
    setDefaultState(this);

    await render(
      <template>
        <MultiSelect
          @content={{this.content}}
          @options={{hash useHeaderSelectedCount=true}}
          @value={{this.value}}
        />
      </template>
    );

    assert
      .dom(".multi-select-header__selected-count")
      .doesNotExist("doesn't render a count when nothing is selected");
  });

  test("useHeaderSelectedCount=false", async function (assert) {
    setDefaultState(this, { value: [1, 2] });

    await render(
      <template>
        <MultiSelect @content={{this.content}} @value={{this.value}} />
      </template>
    );

    assert
      .dom(".multi-select-header__selected-count")
      .doesNotExist("doesn't render a count by default");
  });
});
