import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import {
  click,
  fillIn,
  render,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  registerUniversalDeprecationHandler,
  unregisterUniversalDeprecationHandler,
} from "discourse/lib/deprecated";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DeprecationCounter from "discourse/tests/helpers/deprecation-counter";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";
import DButton from "discourse/ui-kit/d-button";
import DMultiSelect from "discourse/ui-kit/d-multi-select";
import { i18n } from "discourse-i18n";

class TestComponent extends Component {
  @tracked selection = this.args.selection ?? [];

  @action
  onChange(newSelection) {
    this.selection = newSelection;
  }

  @action
  async loadFn(filter) {
    return [
      { id: 1, name: "foo" },
      { id: 2, name: "bar" },
    ].filter((item) => {
      return item.name.toLowerCase().includes(filter.toLowerCase());
    });
  }

  <template>
    <DMultiSelect
      @compareFn={{@compareFn}}
      @disabled={{@disabled}}
      @label={{@label}}
      @loadFn={{if @loadFn @loadFn this.loadFn}}
      @onChange={{this.onChange}}
      @selection={{this.selection}}
    >
      <:selection as |result|>{{result.name}}</:selection>
      <:result as |result|>{{result.name}}</:result>
      <:error as |error|>{{error}}</:error>
    </DMultiSelect>
  </template>
}

module("Integration | ui-kit | DMultiSelect", function (hooks) {
  setupRenderingTest(hooks);

  test("optional footer remains available with no results and can close the menu", async function (assert) {
    const load = async () => [];
    let actions = 0;
    const activate = async (menu) => {
      await menu.close();
      actions++;
    };
    await render(
      <template>
        <DMultiSelect @loadFn={{load}}>
          <:selection as |item|>{{item.name}}</:selection>
          <:result as |item|>{{item.name}}</:result>
          <:footer as |menu|><DButton
              data-test-footer-action
              @action={{fn activate menu}}
              @label="create"
            /></:footer>
        </DMultiSelect>
      </template>
    );
    await click(".d-multi-select-trigger");
    assert
      .dom(".d-multi-select-menu--with-footer")
      .exists("marks the menu for footer-specific styling");
    await fillIn(".d-multi-select__search-input", "nothing");
    assert
      .dom(".d-multi-select__search-no-results")
      .exists("shows empty results");
    assert
      .dom(".d-multi-select__footer [data-test-footer-action]")
      .exists("keeps the footer available");
    await click("[data-test-footer-action]");
    assert.strictEqual(actions, 1, "invokes the footer action");
    assert
      .dom(".d-multi-select__content")
      .doesNotExist("closes the picker before proceeding");
  });

  test("filter", async function (assert) {
    await render(<template><TestComponent /></template>);

    await click(".d-multi-select-trigger");
    assert
      .dom(".d-multi-select__footer")
      .doesNotExist("omits the footer when no block is supplied");
    assert
      .dom(".d-multi-select-menu--with-footer")
      .doesNotExist("does not apply footer styling without a footer block");
    await fillIn(".d-multi-select__search-input", "bar");

    assert.dom(".d-multi-select__result:nth-child(1)").hasText("bar");
    assert.dom(".d-multi-select__result:nth-child(2)").doesNotExist();
  });

  test("@selection", async function (assert) {
    const selection = [{ id: 1, name: "foo" }];

    await render(
      <template><TestComponent @selection={{selection}} /></template>
    );

    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .doesNotExist();
  });

  test("@onChange", async function (assert) {
    await render(<template><TestComponent /></template>);
    await click(".d-multi-select-trigger");
    await click(".d-multi-select__result:nth-child(1)");
    await click(".d-multi-select__result:nth-child(1)");

    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .hasText("bar");
  });

  test("keyboard", async function (assert) {
    await render(<template><TestComponent /></template>);
    await click(".d-multi-select-trigger");
    await triggerKeyEvent(document.activeElement, "keydown", "ArrowDown");

    assert
      .dom(".d-multi-select__result:nth-child(1)")
      .hasClass("--preselected");

    await triggerKeyEvent(document.activeElement, "keydown", "ArrowUp");

    assert
      .dom(".d-multi-select__result:nth-child(1)")
      .hasClass("--preselected");

    await triggerKeyEvent(document.activeElement, "keydown", "ArrowDown");

    assert
      .dom(".d-multi-select__result:nth-child(2)")
      .hasClass("--preselected");

    await triggerKeyEvent(document.activeElement, "keydown", "ArrowDown");

    assert
      .dom(".d-multi-select__result:nth-child(2)")
      .hasClass("--preselected");

    await triggerKeyEvent(document.activeElement, "keydown", "Enter");

    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("bar");
  });

  test("@compareFn", async function (assert) {
    const compareFn = (a, b) => {
      return a.name === b.name;
    };

    const loadFn = async () => {
      return [{ name: "foo" }, { name: "bar" }];
    };

    await render(
      <template>
        <TestComponent @compareFn={{compareFn}} @loadFn={{loadFn}} />
      </template>
    );

    await click(".d-multi-select-trigger");
    await click(".d-multi-select__result:nth-child(1)");
    await click(".d-multi-select__result:nth-child(1)");

    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .hasText("bar");
  });

  test("@label", async function (assert) {
    await render(<template><TestComponent @label="label" /></template>);

    assert.dom(".d-multi-select-trigger__label").hasText("label");
  });

  test("@loadFn", async function (assert) {
    const loadFn = async () => {
      return [
        { id: 1, name: "cat" },
        { id: 2, name: "dog" },
      ];
    };

    await render(<template><TestComponent @loadFn={{loadFn}} /></template>);

    await click(".d-multi-select-trigger");

    assert.dom(".d-multi-select__result:nth-child(1)").hasText("cat");
    assert.dom(".d-multi-select__result:nth-child(2)").hasText("dog");
  });

  test("select item", async function (assert) {
    await render(<template><TestComponent /></template>);
    await click(".d-multi-select-trigger");
    await click(".d-multi-select__result:nth-child(1)");
    await click(".d-multi-select__result:nth-child(1)");

    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .hasText("bar");
  });

  test("selected items are removed from dropdown", async function (assert) {
    await render(<template><TestComponent /></template>);
    await click(".d-multi-select-trigger");

    // Initially both options should be visible
    assert.dom(".d-multi-select__result").exists({ count: 2 });
    assert.dom(".d-multi-select__result:nth-child(1)").hasText("foo");
    assert.dom(".d-multi-select__result:nth-child(2)").hasText("bar");

    // Select the first item
    await click(".d-multi-select__result:nth-child(1)");

    // Check that item appears in selection and only one option remains
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
    assert.dom(".d-multi-select__result").exists({ count: 1 });
    assert.dom(".d-multi-select__result:nth-child(1)").hasText("bar");

    // Select the second item
    await click(".d-multi-select__result:nth-child(1)");

    // Check that both items are selected and no options remain
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .hasText("bar");
    assert.dom(".d-multi-select__result").doesNotExist();
    assert.dom(".d-multi-select__search-no-results").exists();
  });

  test("unselect item via pill removal", async function (assert) {
    await render(<template><TestComponent /></template>);
    await click(".d-multi-select-trigger");
    await click(".d-multi-select__result:nth-child(1)");
    await click(".d-multi-select__result:nth-child(1)");

    // Both items should be selected now and no options should remain
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .hasText("bar");
    assert.dom(".d-multi-select__result").doesNotExist();

    // Remove the first selected item via pill
    await click(".d-multi-select-trigger__selected-item:nth-child(1)");

    // Now only bar should be selected and foo should reappear in dropdown
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("bar");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .doesNotExist();

    // The dropdown should still be open and show the unselected item
    assert.dom(".d-multi-select__result").exists({ count: 1 });
    assert.dom(".d-multi-select__result:nth-child(1)").hasText("foo");
  });

  test("prevents removal of selected item with preventRemoval", async function (assert) {
    const selection = [
      { id: 1, name: "foo", preventRemoval: true },
      { id: 2, name: "bar" },
    ];
    await render(
      <template><TestComponent @selection={{selection}} /></template>
    );

    // Both items are selected
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .hasText("bar");
    assert.dom(".d-multi-select__result").doesNotExist();
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasAria("disabled", "true");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .doesNotHaveAria("disabled");

    // Clicking the first selected item should not remove it
    await click(".d-multi-select-trigger__selected-item:nth-child(1)");

    // Clicking the second selected item should remove it
    await click(".d-multi-select-trigger__selected-item:nth-child(2)");

    // Only the first item should be selected
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .doesNotExist();

    // The other item can now be re-selected in the results
    await click(".d-multi-select-trigger");
    assert.dom(".d-multi-select__result").exists({ count: 1 });
    assert.dom(".d-multi-select__result:nth-child(1)").hasText("bar");
  });

  test("accessible names", async function (assert) {
    const selection = [
      { id: 1, name: "foo", preventRemoval: true },
      { id: 2, name: "bar" },
    ];
    await render(
      <template>
        <TestComponent @label="Pick some" @selection={{selection}} />
      </template>
    );

    assert
      .dom(".d-multi-select-trigger__selection")
      .hasAttribute("role", "group")
      .hasAria("label", "Pick some");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .doesNotHaveAria("label", "locked chips are named by their content");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(2)")
      .hasAria("label", i18n("multi_select.remove_item", { name: "bar" }));
    assert
      .dom(".d-multi-select-trigger__expand-btn")
      .hasAria("label", "Pick some")
      .hasAria("expanded", "false");

    await click(".d-multi-select-trigger");
    assert
      .dom(".d-multi-select-trigger__expand-btn")
      .hasAria("expanded", "true");
  });

  test("@disabled", async function (assert) {
    const selection = [{ id: 1, name: "foo" }];
    await render(
      <template>
        <TestComponent @disabled={{true}} @selection={{selection}} />
      </template>
    );

    assert.dom(".d-multi-select-trigger").hasClass("--disabled");
    assert.dom(".d-multi-select-trigger__selected-item").isDisabled();
    assert.dom(".d-multi-select-trigger__remove-selection-icon").doesNotExist();

    await click(".d-multi-select-trigger");
    assert.dom(".d-multi-select__content").doesNotExist();
    assert.dom(".d-multi-select-trigger__selected-item").hasText("foo");
  });

  test("preselect item", async function (assert) {
    await render(<template><TestComponent /></template>);
    await click(".d-multi-select-trigger");
    await triggerEvent(".d-multi-select__result:nth-child(1)", "mouseenter");

    assert
      .dom(".d-multi-select__result:nth-child(1)")
      .hasClass("--preselected");
  });

  test(":error", async function (assert) {
    const loadFn = async () => {
      throw new Error("error");
    };

    await render(<template><TestComponent @loadFn={{loadFn}} /></template>);
    await click(".d-multi-select-trigger");

    assert.dom(".d-multi-select__error").hasText("Error: error");
  });

  test("prevents duplicate selections when pressing Enter multiple times", async function (assert) {
    await render(<template><TestComponent /></template>);
    await click(".d-multi-select-trigger");

    // Navigate to first item and press Enter
    await triggerKeyEvent(document.activeElement, "keydown", "ArrowDown");
    await triggerKeyEvent(document.activeElement, "keydown", "Enter");

    // Verify first item is selected
    assert
      .dom(".d-multi-select-trigger__selected-item")
      .exists({ count: 1 }, "Should have exactly one selected item");
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");

    // Press Enter again multiple times on the same item
    await triggerKeyEvent(document.activeElement, "keydown", "Enter");
    await triggerKeyEvent(document.activeElement, "keydown", "Enter");
    await triggerKeyEvent(document.activeElement, "keydown", "Enter");

    // Verify still only one item is selected (no duplicates)
    assert
      .dom(".d-multi-select-trigger__selected-item")
      .exists(
        { count: 1 },
        "Should still have exactly one selected item after multiple Enter presses"
      );
    assert
      .dom(".d-multi-select-trigger__selected-item:nth-child(1)")
      .hasText("foo");
  });

  test("Enter key does nothing when no item is preselected", async function (assert) {
    await render(<template><TestComponent /></template>);
    await click(".d-multi-select-trigger");

    // Press Enter without navigating to any item first
    await triggerKeyEvent(document.activeElement, "keydown", "Enter");
    await triggerKeyEvent(document.activeElement, "keydown", "Enter");

    // Verify no items are selected
    assert
      .dom(".d-multi-select-trigger__selected-item")
      .doesNotExist("Should not select any items when no item is preselected");

    // Verify both options are still available
    assert.dom(".d-multi-select__result").exists({ count: 2 });
    assert.dom(".d-multi-select__result:nth-child(1)").hasText("foo");
    assert.dom(".d-multi-select__result:nth-child(2)").hasText("bar");
  });
});

module("Integration | ui-kit | DMultiSelect | deprecation", function (hooks) {
  setupRenderingTest(hooks);

  const ID = "discourse.legacy-select.multi-select";

  hooks.beforeEach(function () {
    disableRaiseOnDeprecation();
    sinon.stub(console, "warn");
    this.counterStub = sinon.stub(
      DeprecationCounter.prototype,
      "incrementCount"
    );
  });

  hooks.afterEach(function () {
    enableRaiseOnDeprecation();
  });

  const reports = (stub) =>
    stub.getCalls().filter((call) => call.args[0] === ID).length;

  test("a render with the new select controls is reported once", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const noop = () => {};
    const urls = [];
    const record = (message, options) => {
      if (options?.id === ID) {
        urls.push(options.url);
      }
    };
    registerUniversalDeprecationHandler(record);

    await render(
      <template>
        <DMultiSelect
          @loadFn={{noop}}
          @onChange={{noop}}
          @selection={{array}}
        />
        <DMultiSelect
          @loadFn={{noop}}
          @onChange={{noop}}
          @selection={{array}}
        />
      </template>
    );

    unregisterUniversalDeprecationHandler(record);
    assert.strictEqual(reports(this.counterStub), 1);
    assert.deepEqual(
      urls,
      ["https://meta.discourse.org/t/-/420984"],
      "links to the upgrade topic"
    );
  });

  test("nothing is reported with the flag off", async function (assert) {
    this.siteSettings.enable_new_select_controls = false;
    const noop = () => {};

    await render(
      <template>
        <DMultiSelect
          @loadFn={{noop}}
          @onChange={{noop}}
          @selection={{array}}
        />
      </template>
    );

    assert.strictEqual(reports(this.counterStub), 0);
  });
});
