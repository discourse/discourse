import { tracked } from "@glimmer/tracking";
import {
  blur,
  click,
  fillIn,
  render,
  settled,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import SimpleList from "discourse/admin/components/simple-list";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

module("Integration | Component | SimpleList", function (hooks) {
  setupRenderingTest(hooks);

  test("adding a value", async function (assert) {
    const values = "vinkas\nosama";
    await render(<template><SimpleList @values={{values}} /></template>);

    assert.dom(".values .value").exists({ count: 2 });
    assert.dom(".add-value-btn").isDisabled("disabled when input is empty");

    await fillIn(".add-value-input", "penar");
    await click(".add-value-btn");

    assert
      .dom(".values .value")
      .exists({ count: 3 }, "adds the value to the list of values");

    assert
      .dom(".values .value[data-index='2'] .value-input")
      .hasValue("penar", "sets the correct value for added item");

    await fillIn(".add-value-input", "eviltrout");
    await triggerKeyEvent(".add-value-input", "keydown", "Enter");

    assert
      .dom(".values .value")
      .exists({ count: 4 }, "adds the value when pressing Enter");
  });

  test("adding a value when list is predefined", async function (assert) {
    const values = "vinkas\nosama";
    const choices = ["vinkas", "osama", "kris", "jeff"];

    await render(
      <template>
        <SimpleList
          @allowAny={{false}}
          @choices={{choices}}
          @values={{values}}
        />
      </template>
    );

    await click(".add-value-input summary");
    assert.dom(".select-kit-row").exists({ count: 2 });
    await click(".select-kit-row");

    assert
      .dom(".values .value")
      .exists({ count: 3 }, "adds the value to the list of values");
  });

  test("adds a choice through a select that holds nothing, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const values = tracked("vinkas\nosama");
    const changes = [];
    const onChange = (collection) => {
      changes.push([...collection]);
      values.value = collection.join("\n");
    };
    const choices = ["vinkas", "osama", "kris", "jeff"];

    await render(
      <template>
        <SimpleList
          @allowAny={{false}}
          @choices={{choices}}
          @onChange={{onChange}}
          @values={{values.value}}
        />
      </template>
    );

    const picker = ".simple-list-input .d-select";
    assert.dom(".simple-list-input .select-kit").doesNotExist();
    assert
      .dom(`${picker} input[role='combobox']`)
      .hasAria("label", "Add item…", "named after what it does");

    await dSelect(picker).open();
    assert.deepEqual(
      [...document.querySelectorAll("[role='option']")].map((row) =>
        row.textContent.trim()
      ),
      ["kris", "jeff"],
      "offers only the choices the list doesn't hold"
    );

    await dSelect(picker).select("jeff");
    assert.deepEqual(changes, [["vinkas", "osama", "jeff"]], "adds the pick");
    assert
      .dom(`${picker} input[role='combobox']`)
      .hasValue("", "and holds nothing afterwards");

    await dSelect(picker).open();
    assert.deepEqual(
      [...document.querySelectorAll("[role='option']")].map((row) =>
        row.textContent.trim()
      ),
      ["kris"]
    );
  });

  test("adds a named choice by its id, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const changes = [];
    const onChange = (collection) => changes.push([...collection]);
    const namedChoices = [
      { id: "home", name: "Home" },
      { id: "chat", name: "Chat" },
      { id: "search", name: "Search" },
    ];

    await render(
      <template>
        <SimpleList
          @namedChoices={{namedChoices}}
          @onChange={{onChange}}
          @values="home"
        />
      </template>
    );

    const picker = ".simple-list-input .d-select";
    await dSelect(picker).open();
    assert.deepEqual(
      [...document.querySelectorAll("[role='option']")].map((row) =>
        row.textContent.trim()
      ),
      ["Chat", "Search"],
      "lists the names of the choices the list doesn't hold"
    );

    await dSelect(picker).select("search");
    assert.deepEqual(changes, [["home", "search"]], "adds the choice's id");
  });

  test("says when a typed value isn't a choice, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const choices = ["latest", "new"];
    const noop = () => {};

    await render(
      <template>
        <SimpleList
          @allowAny={{false}}
          @choices={{choices}}
          @onChange={{noop}}
          @values=""
        />
      </template>
    );

    await dSelect(".simple-list-input .d-select").search("hot");
    assert
      .dom(".d-select__empty")
      .hasText(
        "No choice matches “hot”. This setting only takes its listed choices."
      );
  });

  test("hides the picker once every choice is held, with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const choices = ["latest", "new"];
    const values = "latest\nnew";
    const noop = () => {};

    await render(
      <template>
        <SimpleList
          @allowAny={{false}}
          @choices={{choices}}
          @onChange={{noop}}
          @values={{values}}
        />
      </template>
    );

    assert.dom(".simple-list-input .d-select").doesNotExist();
    assert.dom(".simple-list-input .select-kit").doesNotExist();
  });

  test("changing a value", async function (assert) {
    const done = assert.async();

    const values = "vinkas\nosama";
    const onChange = (collection) => {
      assert.deepEqual(collection, ["vinkas", "jarek"]);
      done();
    };

    await render(
      <template>
        <SimpleList @onChange={{onChange}} @values={{values}} />
      </template>
    );

    await fillIn(".values .value[data-index='1'] .value-input", "jarek");
    await blur(".values .value[data-index='1'] .value-input");

    assert.dom(".values .value[data-index='1'] .value-input").hasValue("jarek");
  });

  test("removing a value", async function (assert) {
    const values = "vinkas\nosama";
    await render(<template><SimpleList @values={{values}} /></template>);

    await click(".values .value[data-index='0'] .remove-value-btn");

    assert
      .dom(".values .value")
      .exists({ count: 1 }, "removes the value from the list of values");

    assert
      .dom(".values .value[data-index='0'] .value-input")
      .hasValue("osama", "removes the correct value");
  });

  test("delimiter support", async function (assert) {
    await render(
      <template>
        <SimpleList @inputDelimiter="|" @values="vinkas|osama" />
      </template>
    );

    await fillIn(".add-value-input", "eviltrout");
    await click(".add-value-btn");

    assert
      .dom(".values .value")
      .exists({ count: 3 }, "adds the value to the list of values");

    assert
      .dom(".values .value[data-index='2'] .value-input")
      .hasValue("eviltrout", "adds the correct value");
  });

  test("updates when values change", async function (assert) {
    const values = tracked("vinkas|osama");

    await render(
      <template>
        <SimpleList @inputDelimiter="|" @values={{values.value}} />
      </template>
    );

    assert
      .dom(".values .value[data-index='0'] .value-input")
      .hasValue("vinkas");

    values.value = "kris|jeff";
    await settled();

    assert.dom(".values .value[data-index='0'] .value-input").hasValue("kris");
  });
});
