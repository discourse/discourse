import { tracked } from "@glimmer/tracking";
import { blur, click, fillIn, render, rerender } from "@ember/test-helpers";
import { module, test } from "qunit";
import ValueList from "discourse/admin/components/value-list";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";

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
