import { tracked } from "@glimmer/tracking";
import {
  blur,
  click,
  fillIn,
  render,
  rerender,
  settled,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import ValueList from "discourse/admin/components/value-list";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

module("Integration | Component | ValueList", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.changes = [];
    this.onChange = (values) => this.changes.push(values);
  });

  test("adding a value", async function (assert) {
    this.values = "vinkas\nosama";

    await render(
      <template>
        <DMenus />
        <ValueList @onChange={{this.onChange}} @values={{this.values}} />
      </template>
    );

    assert
      .dom(".d-reorderable-list__handle")
      .exists("the reorderable arm rendered");

    await selectKit().expand();
    await selectKit().fillInFilter("eviltrout");
    await selectKit().keyboard("Enter");

    assert
      .dom(".values .value")
      .exists({ count: 3 }, "adds the value to the list of values");

    assert.deepEqual(
      this.changes,
      [["vinkas", "osama", "eviltrout"]],
      "it adds the value to the list of values"
    );
  });

  test("changing a value", async function (assert) {
    this.values = "vinkas\nosama";

    await render(
      <template>
        <DMenus />
        <ValueList @onChange={{this.onChange}} @values={{this.values}} />
      </template>
    );

    await fillIn(
      ".values .value[data-reorderable-key='1'] .value-input",
      "jarek"
    );
    await blur(".values .value[data-reorderable-key='1'] .value-input");

    assert
      .dom(".values .value[data-reorderable-key='1'] .value-input")
      .hasValue("jarek");
    assert.deepEqual(
      this.changes,
      [["vinkas", "jarek"]],
      "updates the value list"
    );
  });

  test("removing a value", async function (assert) {
    this.values = "vinkas\nosama";

    await render(
      <template>
        <DMenus />
        <ValueList @onChange={{this.onChange}} @values={{this.values}} />
      </template>
    );

    await click(
      ".values .value[data-reorderable-key='0'] .d-reorderable-list__remove"
    );

    assert
      .dom(".values .value")
      .exists({ count: 1 }, "removes the value from the list of values");

    assert.deepEqual(
      this.changes,
      [["osama"]],
      "it removes the expected value"
    );

    await selectKit().expand();

    assert
      .dom(".select-kit-collection li.select-kit-row span.name")
      .hasText("vinkas", "it adds the removed value to choices");
  });

  test("selecting a value", async function (assert) {
    this.values = "vinkas\nosama";
    this.choices = ["maja", "michael"];

    await render(
      <template>
        <DMenus />
        <ValueList
          @choices={{this.choices}}
          @onChange={{this.onChange}}
          @values={{this.values}}
        />
      </template>
    );

    await selectKit().expand();
    await selectKit().selectRowByValue("maja");

    assert
      .dom(".values .value")
      .exists({ count: 3 }, "adds the value to the list of values");

    assert.deepEqual(
      this.changes,
      [["vinkas", "osama", "maja"]],
      "it adds the value to the list of values"
    );
  });

  test("array support", async function (assert) {
    const values = tracked(["vinkas", "osama"]);

    await render(
      <template>
        <DMenus />
        <ValueList
          @inputType="array"
          @onChange={{this.onChange}}
          @values={{values.value}}
        />
      </template>
    );

    await selectKit().expand();
    await selectKit().fillInFilter("eviltrout");
    await selectKit().selectRowByValue("eviltrout");

    assert
      .dom(".values .value")
      .exists({ count: 3 }, "adds the value to the list of values");

    assert.deepEqual(
      this.changes,
      [["vinkas", "osama", "eviltrout"]],
      "it adds the value to the list of values"
    );
  });

  test("delimiter support", async function (assert) {
    this.values = "vinkas|osama";

    await render(
      <template>
        <DMenus />
        <ValueList
          @inputDelimiter="|"
          @onChange={{this.onChange}}
          @values={{this.values}}
        />
      </template>
    );

    await selectKit().expand();
    await selectKit().fillInFilter("eviltrout");
    await selectKit().keyboard("Enter");

    assert
      .dom(".values .value")
      .exists({ count: 3 }, "adds the value to the list of values");

    assert.deepEqual(
      this.changes,
      [["vinkas", "osama", "eviltrout"]],
      "it adds the value to the list of values"
    );
  });

  test("adds picked and typed values with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.values = "vinkas\nosama";
    this.choices = ["", "maja", "michael", "osama"];

    await render(
      <template>
        <ValueList
          @choices={{this.choices}}
          @onChange={{this.onChange}}
          @values={{this.values}}
        />
      </template>
    );

    const add = ".value-list .d-select";
    await dSelect(add).open();
    assert
      .dSelect(add)
      .hasOptions(
        ["maja", "michael"],
        "offers the choices the list doesn't hold, never a blank one"
      );

    await dSelect(add).select("maja");
    assert.deepEqual(
      this.changes.at(-1),
      ["vinkas", "osama", "maja"],
      "adds a choice"
    );
    assert.dSelect(add).hasName("", "the add field holds nothing afterwards");

    await dSelect(add).selectCreate("eviltrout");
    assert.deepEqual(
      this.changes.at(-1),
      ["vinkas", "osama", "maja", "eviltrout"],
      "adds a typed value"
    );

    await click(
      ".values .value[data-reorderable-key='0'] .d-reorderable-list__remove"
    );
    await dSelect(add).open();
    assert.dSelect(add).hasOption("vinkas", "offers a removed value again");
  });

  test("refuses typed values it can't store with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const allowAny = tracked(false);
    this.values = "a";

    await render(
      <template>
        <ValueList
          @allowAny={{allowAny.value}}
          @choices={{array "b"}}
          @inputDelimiter="|"
          @values={{this.values}}
        />
      </template>
    );

    const add = ".value-list .d-select";
    await dSelect(add).open();
    assert
      .dSelect(add)
      .hasNoMessage("typeHint", "the list doesn't ask for new values");

    await dSelect(add).search("zed");
    assert
      .dSelect(add)
      .hasNoCreateOption(
        "a list that allows only its choices takes no typed value"
      );
    assert
      .dSelect(add)
      .hasMessage(
        "empty",
        i18n("admin.site_settings.value_list.not_a_choice", { value: "zed" }),
        "and says why"
      );

    allowAny.value = true;
    await dSelect(add).search("x|y");
    assert
      .dSelect(add)
      .hasNoCreateOption("a value can't hold the list's separator");
    assert
      .dSelect(add)
      .hasMessage(
        "empty",
        i18n("admin.site_settings.compact_list.not_allowed"),
        "and says why"
      );

    await dSelect(add).search("zed");
    assert.dSelect(add).hasCreateOption(undefined, "any other value is taken");
  });

  test("adds typed values from a text field when the list has no choices, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.values = "a|b";

    await render(
      <template>
        <ValueList
          @inputDelimiter="|"
          @onChange={{this.onChange}}
          @values={{this.values}}
        />
      </template>
    );

    assert
      .dom(".value-list .d-select")
      .doesNotExist("no dropdown when there is nothing to suggest");
    assert
      .dom(".value-list .add-value-input")
      .hasAttribute(
        "placeholder",
        i18n("admin.site_settings.simple_list.add_item")
      );

    await fillIn(".value-list .add-value-input", "c");
    const enter = new KeyboardEvent("keydown", {
      key: "Enter",
      bubbles: true,
      cancelable: true,
    });
    document.querySelector(".value-list .add-value-input").dispatchEvent(enter);
    await settled();
    assert.deepEqual(
      this.changes.at(-1),
      ["a", "b", "c"],
      "Enter adds the value"
    );
    assert.true(
      enter.defaultPrevented,
      "and doesn't also submit a form around the list"
    );
    assert
      .dom(".value-list .add-value-input")
      .hasValue("", "and clears the field");

    await fillIn(".value-list .add-value-input", "d");
    await click(".value-list .add-value-btn");
    assert.deepEqual(
      this.changes.at(-1),
      ["a", "b", "c", "d"],
      "the button adds it too"
    );

    await fillIn(".value-list .add-value-input", "x|y");
    assert
      .dom(".value-list .add-value-btn")
      .isDisabled("a value can't hold the list's separator");
    await triggerKeyEvent(".value-list .add-value-input", "keydown", "Enter");
    assert.strictEqual(this.changes.length, 2, "Enter doesn't add it either");

    await click(
      ".values .value[data-reorderable-key='0'] .d-reorderable-list__remove"
    );
    assert
      .dom(".value-list .d-select")
      .doesNotExist("removing a value keeps the text field");
  });

  test("names the text field and follows the disabled state with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const disabled = tracked(false);
    this.values = "a";

    await render(
      <template>
        <ValueList
          @addKey="admin.site_settings.add_url"
          @disabled={{disabled.value}}
          @values={{this.values}}
        />
      </template>
    );

    assert
      .dom(".value-list .add-value-input")
      .hasAttribute("placeholder", i18n("admin.site_settings.add_url"))
      .hasAria("label", i18n("admin.site_settings.add_url"));

    await fillIn(".value-list .add-value-input", "b");
    disabled.value = true;
    await settled();

    assert.dom(".value-list .add-value-input").isDisabled();
    assert
      .dom(".value-list .add-value-btn")
      .isDisabled("even with a value typed");
  });

  test("hides the add field once every choice is held and nothing else is allowed, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.values = "a|b";

    await render(
      <template>
        <ValueList
          @allowAny={{false}}
          @choices={{array "a" "b"}}
          @inputDelimiter="|"
          @values={{this.values}}
        />
      </template>
    );

    assert
      .dom(".value-list .d-select")
      .doesNotExist("there is nothing left to add");
    assert.dom(".value-list .add-value-input").doesNotExist();

    await click(
      ".values .value[data-reorderable-key='0'] .d-reorderable-list__remove"
    );
    assert
      .dom(".value-list .d-select")
      .exists("removing a choice offers it again");
  });

  test("keeps the choice field when the last choice is added, if typed values are allowed, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.values = "a";

    await render(
      <template>
        <ValueList
          @choices={{array "a" "b"}}
          @inputDelimiter="|"
          @onChange={{this.onChange}}
          @values={{this.values}}
        />
      </template>
    );

    await dSelect(".value-list .d-select").select("b");
    assert.deepEqual(this.changes.at(-1), ["a", "b"]);
    assert
      .dom(".value-list .d-select")
      .exists("the field doesn't turn into a text field under the user");

    await dSelect(".value-list .d-select").open();
    assert
      .dSelect(".value-list .d-select")
      .hasMessage(
        "empty",
        i18n("d_select.type_to_add"),
        "with every choice held, it asks for a typed value"
      );
  });

  test("updates when @values changes", async function (assert) {
    const values = tracked("vinkas\nosama");

    await render(<template><ValueList @values={{values.value}} /></template>);

    values.value = "maja";
    await rerender();

    assert.dom(".values .value-input").hasValue("maja");
  });

  test("applies attributes to the wrapper", async function (assert) {
    await render(<template><ValueList class="extra" @values="a" /></template>);

    assert.dom(".value-list.extra").exists();
  });
});
