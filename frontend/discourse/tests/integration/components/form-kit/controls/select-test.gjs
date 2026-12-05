import { hash } from "@ember/helper";
import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import Form from "discourse/components/form";
import {
  registerUniversalDeprecationHandler,
  unregisterUniversalDeprecationHandler,
  withSilencedDeprecationsAsync,
} from "discourse/lib/deprecated";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
import DeprecationCounter from "discourse/tests/helpers/deprecation-counter";
import formKit from "discourse/tests/helpers/form-kit-helper";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { NO_VALUE_OPTION } from "discourse/ui-kit/d-native-select";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const FRUITS = [
  { id: 1, name: "Mango" },
  { id: 2, name: "Apple" },
  { id: 3, name: "Coconut" },
];

const LETTERS = [
  { value: "a", label: "Alpha" },
  { value: "b", label: "Bravo" },
];

const BLANK_CHOICE = [
  { id: "", name: "Any" },
  { id: "x", name: "Ex" },
];

const LOCALES = [
  {
    name: "English",
    value: "en",
    native_name: "English",
    localized_name: "English",
  },
  {
    name: "French (Français)",
    value: "fr",
    native_name: "Français",
    localized_name: "French",
  },
];

const LOCALE_OPTIONS = LOCALES.map(({ value, name }) => ({ id: value, name }));

/** The field's container, by name. */
function fieldOf(name = "foo") {
  return document.querySelector(`.form-kit__field[data-name='${name}']`);
}

/** The DSelect root inside a field. */
function selectRoot(name = "foo") {
  return fieldOf(name).querySelector(".d-select");
}

/** The element that carries the field's combobox role. */
function comboboxOf(name = "foo") {
  return fieldOf(name).querySelector("[role='combobox']");
}

/** The text of the elements an `aria-labelledby`/`aria-describedby` list points at. */
function referencedText(ids) {
  return (ids ?? "")
    .split(/\s+/)
    .filter(Boolean)
    .map((id) => document.getElementById(id)?.textContent.trim() ?? "")
    .join(" ")
    .trim();
}

/** The none row of an open DSelect. */
function noneRow() {
  return document.querySelector("[role='option'].--none");
}

/** What a typeahead trigger shows: its typed value, else its placeholder. */
function triggerText(name = "foo") {
  const input = fieldOf(name).querySelector(".d-select__input");
  return input.value || input.getAttribute("placeholder");
}

/**
 * Renders yielded options, which FormKit still supports but deprecates.
 *
 * @param {object} template
 * @returns {Promise<void>}
 */
function renderMarkup(template) {
  return withSilencedDeprecationsAsync(
    "discourse.legacy-select.form-kit-option-yield",
    () => render(template)
  );
}

module(
  "Integration | Component | FormKit | Controls | Select",
  function (hooks) {
    setupRenderingTest(hooks);

    test("default", async function (assert) {
      let data = { foo: "option-2" };
      const mutateData = (x) => (data = x);

      await renderMarkup(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="select" as |field|>
              <field.Control as |select|>
                <select.Option @value="option-1">Option 1</select.Option>
                <select.Option @value="option-2">Option 2</select.Option>
                <select.Option @value="option-3">Option 3</select.Option>
              </field.Control>
            </form.Field>
          </Form>
        </template>
      );

      assert.deepEqual(data, { foo: "option-2" });
      assert.form().field("foo").hasValue("option-2");

      await formKit().field("foo").select("option-3");

      assert.form().field("foo").hasValue("option-3");

      await formKit().submit();

      assert.deepEqual(data, { foo: "option-3" });
    });

    test("selecting none", async function (assert) {
      let data = { foo: "option-2" };
      const mutateData = (x) => (data = x);

      await renderMarkup(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="select" as |field|>
              <field.Control as |select|>
                <select.Option @value="option-1">Option 1</select.Option>
                <select.Option @value="option-2">Option 2</select.Option>
              </field.Control>
            </form.Field>
          </Form>
        </template>
      );

      await formKit().field("foo").select(NO_VALUE_OPTION);

      assert.form().field("foo").hasValue(NO_VALUE_OPTION);

      await formKit().submit();

      assert.true(
        Object.hasOwn(data, "foo"),
        "the key is kept in the submitted data"
      );
      assert.strictEqual(
        data.foo,
        null,
        "the value is null, so it survives JSON serialization"
      );
    });

    test("@disabled", async function (assert) {
      await renderMarkup(
        <template>
          <Form as |form|>
            <form.Field
              @disabled={{true}}
              @name="foo"
              @title="Foo"
              @type="select"
              as |field|
            >
              <field.Control as |select|>
                <select.Option @value="option-1">Option 1</select.Option>
              </field.Control>
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".form-kit__control-select").hasAttribute("disabled");
    });

    for (const newControls of [false, true]) {
      const mode = newControls ? "new controls" : "old controls";

      test(`offers a worded none by the field's none rule, ${mode}`, async function (assert) {
        this.siteSettings.enable_new_select_controls = newControls;
        const offersNone = async () =>
          (await formKit().field("foo").options()).includes(NO_VALUE_OPTION);

        await render(
          <template>
            <Form as |form|>
              <form.Field
                @name="foo"
                @title="Foo"
                @type="select"
                @validation="required"
                as |field|
              >
                <field.Control @nonePlaceholder="Any" @options={{FRUITS}} />
              </form.Field>
            </Form>
          </template>
        );

        assert.strictEqual(
          await offersNone(),
          !newControls,
          "only a blank native select needs the row, to show that nothing is picked"
        );

        await render(
          <template>
            <Form @data={{hash foo=1}} as |form|>
              <form.Field
                @name="foo"
                @title="Foo"
                @type="select"
                @validation="required"
                as |field|
              >
                <field.Control @nonePlaceholder="Any" @options={{FRUITS}} />
              </form.Field>
            </Form>
          </template>
        );

        assert.false(
          await offersNone(),
          "a required field holding a value doesn't offer none"
        );

        await render(
          <template>
            <Form @data={{hash foo=1}} as |form|>
              <form.Field @name="foo" @title="Foo" @type="select" as |field|>
                <field.Control @nonePlaceholder="Any" @options={{FRUITS}} />
              </form.Field>
            </Form>
          </template>
        );

        assert.true(await offersNone(), "an optional field offers none");

        await render(
          <template>
            <Form @data={{hash foo=1}} as |form|>
              <form.Field @name="foo" @title="Foo" @type="select" as |field|>
                <field.Control
                  @includeNone={{false}}
                  @nonePlaceholder="Any"
                  @options={{FRUITS}}
                />
              </form.Field>
            </Form>
          </template>
        );

        assert.false(
          await offersNone(),
          "@includeNone=false removes none from an optional field holding a value"
        );
      });
    }
  }
);

module(
  "Integration | Component | FormKit | Controls | Select | options as data",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("lists the options and submits the picked option's own value", async function (assert) {
      let data = { foo: 1 };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(fieldOf().querySelector("select")).doesNotExist();
      assert.dSelect(selectRoot()).hasValue("1");
      assert.dSelect(selectRoot()).hasName("Mango");

      await dSelect(selectRoot()).open();
      assert.dSelect(selectRoot()).hasOption(2);
      assert.dSelect(selectRoot()).hasOption(3);

      await dSelect(selectRoot()).select(2);
      await formKit().submit();

      assert.strictEqual(data.foo, 2, "the number, not its string");
    });

    test("reads the value and label from the given fields", async function (assert) {
      let data = { foo: "a" };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Letter" @type="select" as |field|>
              <field.Control
                @labelField="label"
                @options={{LETTERS}}
                @valueField="value"
              />
            </form.Field>
          </Form>
        </template>
      );

      assert.dSelect(selectRoot()).hasName("Alpha");

      await dSelect(selectRoot()).select("b");
      await formKit().submit();

      assert.strictEqual(data.foo, "b");
    });

    test("shows a held string id as its numeric option", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo="3"}} as |form|>
            <form.Field
              @name="foo"
              @title="Fruit"
              @type="select"
              @validation="required"
              as |field|
            >
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dSelect(selectRoot()).hasName("Coconut");
      assert.dom(selectRoot()).doesNotHaveAttribute("data-unresolved");
    });

    test("holds a blank value as no selection", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=""}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dSelect(selectRoot()).hasNoSelection();
      assert
        .dom(selectRoot())
        .doesNotHaveAttribute(
          "data-unresolved",
          "a blank value is not an unknown option"
        );
    });

    test("holds a blank value as the option keyed blank when there is one", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=""}} as |form|>
            <form.Field @name="foo" @title="Kind" @type="select" as |field|>
              <field.Control @options={{BLANK_CHOICE}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dSelect(selectRoot()).hasName("Any");
    });

    test("an optional field that names no none has a clear button and submits null for it", async function (assert) {
      let data = { foo: 2 };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      await dSelect(selectRoot()).open();
      assert.dom(noneRow()).doesNotExist("no row stands for nothing");

      await dSelect(selectRoot()).clear();
      assert.strictEqual(triggerText(), i18n("select_placeholder"));
      await formKit().submit();

      assert.true(Object.hasOwn(data, "foo"), "the key is kept");
      assert.strictEqual(data.foo, null);
    });

    test("a required field that holds a value can't be emptied", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=2}} as |form|>
            <form.Field
              @name="foo"
              @title="Fruit"
              @type="select"
              @validation="required"
              as |field|
            >
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".d-select__clear").doesNotExist();
      await dSelect(selectRoot()).open();
      assert.dom(noneRow()).doesNotExist();
    });

    test("a blank required field asks for a choice", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field
              @name="foo"
              @title="Fruit"
              @type="select"
              @validation="required"
              as |field|
            >
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.strictEqual(triggerText(), i18n("select_placeholder"));

      await dSelect(selectRoot()).open();
      assert.dom(noneRow()).doesNotExist();
    });

    test("@includeNone=false keeps an optional field's value", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=2}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @includeNone={{false}} @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".d-select__clear").doesNotExist();
      await dSelect(selectRoot()).open();
      assert.dom(noneRow()).doesNotExist();
    });

    test("@nonePlaceholder names the none option and a blank field", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=2 bar=null}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @nonePlaceholder="Default" @options={{FRUITS}} />
            </form.Field>
            <form.Field @name="bar" @title="Other" @type="select" as |field|>
              <field.Control @nonePlaceholder="Default" @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.strictEqual(triggerText("bar"), "Default");
      assert
        .dom(".d-select__clear")
        .doesNotExist("none is a choice in the list, not an empty field");

      await dSelect(selectRoot()).open();
      assert.dom(noneRow()).hasText("Default");
    });

    test("@clearMode=button makes @nonePlaceholder a placeholder only", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=2}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control
                @clearMode="button"
                @nonePlaceholder="Pick a fruit"
                @options={{FRUITS}}
              />
            </form.Field>
          </Form>
        </template>
      );

      await dSelect(selectRoot()).open();
      assert.dom(noneRow()).doesNotExist();

      await dSelect(selectRoot()).clear();
      assert.strictEqual(triggerText(), "Pick a fruit");
    });

    test("@variant=static draws a static select", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=1}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{FRUITS}} @variant="static" />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(fieldOf().querySelector(".d-select__input")).doesNotExist();
      assert.dom(selectRoot()).hasAttribute("role", "combobox");
    });

    test("a disabled option is offered but not pickable", async function (assert) {
      const options = [
        selectOption({ id: 1, name: "Mango" }, { disabled: true }),
        { id: 2, name: "Apple" },
      ];

      await render(
        <template>
          <Form @data={{hash foo=2}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{options}} />
            </form.Field>
          </Form>
        </template>
      );

      await dSelect(selectRoot()).open();
      assert.dSelect(selectRoot()).hasDisabledOption(1);
    });

    test("@multiple submits an array of the options' own values", async function (assert) {
      let data = { foo: ["3"] };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Fruits" @type="select" as |field|>
              <field.Control @multiple={{true}} @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dSelect(selectRoot()).hasName("Coconut");

      await dSelect(selectRoot()).open();
      assert.dom(noneRow()).doesNotExist("a multiple field has no none option");

      await dSelect(selectRoot()).select(1);
      await formKit().submit();

      assert.deepEqual(data.foo, [3, 1]);
    });

    test("@multiple submits an empty array once emptied", async function (assert) {
      let data = { foo: [2] };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Fruits" @type="select" as |field|>
              <field.Control @multiple={{true}} @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      await dSelect(selectRoot()).remove(2);
      assert.strictEqual(
        triggerText(),
        i18n("d_select.add_placeholder"),
        "an empty field asks for more, as every multi-select does"
      );
      await formKit().submit();

      assert.deepEqual(data.foo, []);
    });

    test("@allowCreate stores a typed value and shows it when held", async function (assert) {
      let data = { foo: "zulu", bar: ["a"] };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="select" as |field|>
              <field.Control
                @allowCreate={{true}}
                @labelField="label"
                @options={{LETTERS}}
                @valueField="value"
              />
            </form.Field>
            <form.Field @name="bar" @title="Bar" @type="select" as |field|>
              <field.Control
                @allowCreate={{true}}
                @labelField="label"
                @multiple={{true}}
                @options={{LETTERS}}
                @valueField="value"
              />
            </form.Field>
          </Form>
        </template>
      );

      assert
        .dSelect(selectRoot())
        .hasLabel("zulu", "a held value outside the list is its own label");

      await dSelect(selectRoot()).search(" yankee ");
      await click("[role='option'].--create");
      assert.dSelect(selectRoot()).hasLabel("yankee");

      await dSelect(selectRoot("bar")).search("xray");
      await click("[role='option'].--create");
      await dSelect(selectRoot("bar")).close();
      await formKit().submit();

      assert.strictEqual(data.foo, "yankee");
      assert.deepEqual(data.bar, ["a", "xray"]);
    });

    test("a held value outside the list stays unknown without @allowCreate", async function (assert) {
      const data = { foo: "zulu" };

      await render(
        <template>
          <Form @data={{data}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="select" as |field|>
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert
        .dSelect(selectRoot())
        .hasLabel(i18n("d_select.unresolved_value", { value: "zulu" }));
    });
  }
);

module(
  "Integration | Component | FormKit | Controls | Select | field contract",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("is the field's combobox, named and described by the field", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field
              @description="Pick one"
              @name="foo"
              @title="Fruit"
              @type="select"
              as |field|
            >
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      const combobox = comboboxOf();
      const label = fieldOf().querySelector("label.form-kit__container-title");

      assert.strictEqual(combobox.id, label.htmlFor, "the label points at it");
      assert.true(
        referencedText(combobox.getAttribute("aria-labelledby")).includes(
          "Fruit"
        ),
        "named by the field's title"
      );
      assert.true(
        referencedText(combobox.getAttribute("aria-describedby")).includes(
          "Pick one"
        ),
        "described by the field's description"
      );
    });

    test("is marked required and, after a failed submit, invalid", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field
              @name="foo"
              @title="Fruit"
              @type="select"
              @validation="required"
              as |field|
            >
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(comboboxOf()).hasAria("required", "true");

      await formKit().submit();

      assert.dom(comboboxOf()).hasAria("invalid", "true");
    });

    test("is disabled with its field", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field
              @disabled={{true}}
              @name="foo"
              @title="Fruit"
              @type="select"
              as |field|
            >
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dSelect(selectRoot()).isDisabled();
    });

    test("is still named by a hidden title", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field
              @name="foo"
              @showTitle={{false}}
              @title="Fruit"
              @type="select"
              as |field|
            >
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      const ids = comboboxOf().getAttribute("aria-labelledby");
      assert.strictEqual(referencedText(ids), "Fruit");
      assert
        .dom(document.getElementById(ids.split(/\s+/)[0]))
        .isNotVisible("the naming text isn't shown");
    });

    test("clicking the title focuses a static select", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=1}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{FRUITS}} @variant="static" />
            </form.Field>
          </Form>
        </template>
      );

      await click(fieldOf().querySelector("label.form-kit__container-title"));

      assert.strictEqual(document.activeElement, comboboxOf());
    });

    test("clicking the title's tooltip doesn't focus the select", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=1}} as |form|>
            <form.Field
              @name="foo"
              @title="Fruit"
              @tooltip="Help"
              @type="select"
              as |field|
            >
              <field.Control @options={{FRUITS}} @variant="static" />
            </form.Field>
          </Form>
        </template>
      );

      await click(fieldOf().querySelector(".fk-d-tooltip__trigger"));

      assert.notStrictEqual(document.activeElement, comboboxOf());
    });
  }
);

module(
  "Integration | Component | FormKit | Controls | Select | options as data, old controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = false;
    });

    test("draws native options and submits the picked option's own value", async function (assert) {
      let data = { foo: 1 };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      const select = fieldOf().querySelector("select.form-kit__control-select");
      assert.dom(selectRoot()).doesNotExist();
      assert.dom(select).hasValue("1");
      assert.dom(select.querySelector("option[value='3']")).hasText("Coconut");

      await fillIn(select, "2");
      await formKit().submit();

      assert.strictEqual(data.foo, 2, "the number, not its string");
    });

    test("shows a held string id as its numeric option", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo="3"}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(fieldOf().querySelector("select")).hasValue("3");
    });

    test("keeps the none rule and submits null for none", async function (assert) {
      let data = { foo: 2 };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @nonePlaceholder="Default" @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert
        .dom(fieldOf().querySelector(`option[value='${NO_VALUE_OPTION}']`))
        .hasText("Default");
      assert
        .dom(fieldOf().querySelector("select"))
        .hasValue("2", "the held option is selected beside the none option");

      await fillIn(fieldOf().querySelector("select"), NO_VALUE_OPTION);
      await formKit().submit();

      assert.true(Object.hasOwn(data, "foo"));
      assert.strictEqual(data.foo, null);
    });

    test("a disabled option is a disabled native option", async function (assert) {
      const options = [
        selectOption({ id: 1, name: "Mango" }, { disabled: true }),
        { id: 2, name: "Apple" },
      ];

      await render(
        <template>
          <Form @data={{hash foo=2}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{options}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(fieldOf().querySelector("option[value='1']")).isDisabled();
    });

    test("@variant=static still draws the native select", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo=1}} as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{FRUITS}} @variant="static" />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(fieldOf().querySelector("select")).exists();
      assert.dom(selectRoot()).doesNotExist();
    });

    test("a divider doesn't change which control is drawn", async function (assert) {
      const options = [
        selectOption({ id: 1, name: "Mango" }, { divider: "after" }),
        { id: 2, name: "Kiwi" },
      ];

      await render(
        <template>
          <Form as |form|>
            <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
              <field.Control @options={{options}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(fieldOf().querySelector("select")).exists();
    });

    test("a hidden title still names the native select", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field
              @name="foo"
              @showTitle={{false}}
              @title="Fruit"
              @type="select"
              as |field|
            >
              <field.Control @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.strictEqual(
        referencedText(
          fieldOf().querySelector("select").getAttribute("aria-labelledby")
        ),
        "Fruit"
      );
    });

    test("a field using DSelect-only arguments draws DSelect", async function (assert) {
      const iconOptions = [
        selectOption({ id: 1, name: "Mango" }, { icon: "star" }),
      ];
      const optionsFn = () => FRUITS;

      await render(
        <template>
          <Form as |form|>
            <form.Field @name="foo" @title="A" @type="select" as |field|>
              <field.Control @iconField="icon" @options={{FRUITS}} />
            </form.Field>
            <form.Field @name="bar" @title="B" @type="select" as |field|>
              <field.Control @options={{optionsFn}} />
            </form.Field>
            <form.Field @name="baz" @title="C" @type="select" as |field|>
              <field.Control @options={{iconOptions}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(selectRoot("foo")).exists("@iconField");
      assert.dom(selectRoot("bar")).exists("a function for @options");
      assert.dom(selectRoot("baz")).exists("an option with an icon setting");
    });

    test("@multiple draws the multi-select and submits the options' own values", async function (assert) {
      let data = { foo: ["3", 9] };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Fruits" @type="select" as |field|>
              <field.Control @multiple={{true}} @options={{FRUITS}} />
            </form.Field>
          </Form>
        </template>
      );

      const picker = selectKit(
        ".form-kit__field[data-name='foo'] .multi-select"
      );
      assert.true(
        picker.header().name().includes("Coconut"),
        "a held string id shows as its numeric option"
      );

      await picker.expand();
      await picker.selectRowByValue(1);
      await formKit().submit();

      assert.deepEqual(
        data.foo,
        [3, 9, 1],
        "own types, keeping a held value that isn't an option"
      );
    });
  }
);

module(
  "Integration | Component | FormKit | Controls | Select | recipe",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.siteSettings.available_locales = LOCALES;
    });

    test("draws the recipe with the field contract", async function (assert) {
      let data = { foo: "fr" };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field
              @description="Pick one"
              @name="foo"
              @title="Language"
              @type="select"
              as |field|
            >
              <field.Control @recipe={{component DSelectLocale}} />
            </form.Field>
          </Form>
        </template>
      );

      const combobox = comboboxOf();
      const label = fieldOf().querySelector("label.form-kit__container-title");

      assert.dSelect(selectRoot()).hasValue("fr");
      assert.strictEqual(combobox.id, label.htmlFor);
      assert.true(
        referencedText(combobox.getAttribute("aria-labelledby")).includes(
          "Language"
        )
      );
      assert.true(
        referencedText(combobox.getAttribute("aria-describedby")).includes(
          "Pick one"
        )
      );

      await dSelect(selectRoot()).select("en");
      await formKit().submit();

      assert.strictEqual(data.foo, "en");
    });

    test("@multiple goes to the recipe", async function (assert) {
      let data = { foo: ["fr"] };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field
              @name="foo"
              @title="Languages"
              @type="select"
              as |field|
            >
              <field.Control
                @multiple={{true}}
                @recipe={{component DSelectLocale}}
              />
            </form.Field>
          </Form>
        </template>
      );

      await dSelect(selectRoot()).select("en");
      await formKit().submit();

      assert.deepEqual(data.foo, ["fr", "en"]);
    });

    test("the field's none rule wins over the recipe's curried one", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo="fr"}} as |form|>
            <form.Field
              @name="foo"
              @title="Language"
              @type="select"
              @validation="required"
              as |field|
            >
              <field.Control
                @recipe={{component DSelectLocale noneOption=true}}
              />
            </form.Field>
          </Form>
        </template>
      );

      await dSelect(selectRoot()).open();
      assert.dom(noneRow()).doesNotExist();
    });

    test("a recipe field offers none when asked, worded by its curried texts", async function (assert) {
      await render(
        <template>
          <Form @data={{hash foo="fr"}} as |form|>
            <form.Field @name="foo" @title="Language" @type="select" as |field|>
              <field.Control
                @includeNone={{true}}
                @recipe={{component
                  DSelectLocale
                  texts=(hash noneLabel="Site default")
                }}
              />
            </form.Field>
          </Form>
        </template>
      );

      await dSelect(selectRoot()).open();
      assert.dom(noneRow()).hasText("Site default");
    });

    test("with the flag off, a recipe field with @options draws them natively", async function (assert) {
      this.siteSettings.enable_new_select_controls = false;
      let data = { foo: "fr" };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Language" @type="select" as |field|>
              <field.Control
                @options={{LOCALE_OPTIONS}}
                @recipe={{component DSelectLocale}}
              />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(selectRoot()).doesNotExist();
      await fillIn(fieldOf().querySelector("select"), "en");
      await formKit().submit();

      assert.strictEqual(data.foo, "en");
    });

    test("with the flag off, a recipe field without @options draws the recipe", async function (assert) {
      this.siteSettings.enable_new_select_controls = false;

      await render(
        <template>
          <Form @data={{hash foo="fr"}} as |form|>
            <form.Field @name="foo" @title="Language" @type="select" as |field|>
              <field.Control @recipe={{component DSelectLocale}} />
            </form.Field>
          </Form>
        </template>
      );

      assert.dSelect(selectRoot()).hasValue("fr");
    });
  }
);

module(
  "Integration | Component | FormKit | Controls | Select | yielded options, new controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("yielded options stay a native select with the flag on", async function (assert) {
      let data = { foo: "option-1" };
      const mutateData = (x) => (data = x);

      await renderMarkup(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="select" as |field|>
              <field.Control as |select|>
                <select.Option @value="option-1">Option 1</select.Option>
                <select.Option @value="option-2">Option 2</select.Option>
              </field.Control>
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(selectRoot()).doesNotExist();
      await fillIn(fieldOf().querySelector("select"), "option-2");
      await formKit().submit();

      assert.strictEqual(data.foo, "option-2");
    });
  }
);

module(
  "Integration | Component | FormKit | Controls | Select | yielded options deprecation",
  function (hooks) {
    setupRenderingTest(hooks);

    /**
     * Runs `steps` and returns the ids of the deprecations they fired.
     *
     * @param {() => Promise<void>} steps
     * @returns {Promise<string[]>}
     */
    async function deprecationsFiredBy(steps) {
      const fired = [];
      const record = (message, options) => fired.push(options?.id);
      const warnStub = sinon.stub(console, "warn");
      const counterStub = sinon.stub(
        DeprecationCounter.prototype,
        "incrementCount"
      );
      registerUniversalDeprecationHandler(record);
      disableRaiseOnDeprecation();

      try {
        await steps();
      } finally {
        enableRaiseOnDeprecation();
        unregisterUniversalDeprecationHandler(record);
        counterStub.restore();
        warnStub.restore();
      }

      return fired;
    }

    test("yielded options fire the deprecation once per control", async function (assert) {
      const fired = await deprecationsFiredBy(async () => {
        await render(
          <template>
            <Form as |form|>
              <form.Field @name="foo" @title="Foo" @type="select" as |field|>
                <field.Control as |select|>
                  <select.Option @value="a">A</select.Option>
                  <select.Option @value="b">B</select.Option>
                </field.Control>
              </form.Field>
            </Form>
          </template>
        );
        await fillIn(fieldOf().querySelector("select"), "b");
      });

      assert.deepEqual(
        fired.filter(
          (id) => id === "discourse.legacy-select.form-kit-option-yield"
        ),
        ["discourse.legacy-select.form-kit-option-yield"]
      );
    });

    test("options passed as data fire no deprecation", async function (assert) {
      const fired = await deprecationsFiredBy(() =>
        render(
          <template>
            <Form as |form|>
              <form.Field @name="foo" @title="Foo" @type="select" as |field|>
                <field.Control @options={{FRUITS}} />
              </form.Field>
            </Form>
          </template>
        )
      );

      assert.false(
        fired.includes("discourse.legacy-select.form-kit-option-yield")
      );
    });
  }
);

module(
  "Integration | Component | FormKit | Controls | Select | test helpers",
  function (hooks) {
    setupRenderingTest(hooks);

    for (const newControls of [false, true]) {
      const mode = newControls ? "new controls" : "old controls";

      test(`select() and hasValue() drive the field, ${mode}`, async function (assert) {
        this.siteSettings.enable_new_select_controls = newControls;
        let data = { foo: 1 };
        const mutateData = (x) => (data = x);

        await render(
          <template>
            <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
              <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
                <field.Control @options={{FRUITS}} />
              </form.Field>
            </Form>
          </template>
        );

        assert.form().field("foo").hasValue("1");

        await formKit().field("foo").select(2);

        assert.form().field("foo").hasValue("2");
        assert.strictEqual(formKit().field("foo").value(), "2");

        await formKit().submit();
        assert.strictEqual(data.foo, 2);
      });

      test(`selectNone() leaves the field with no value, ${mode}`, async function (assert) {
        this.siteSettings.enable_new_select_controls = newControls;
        let data = { foo: 1 };
        const mutateData = (x) => (data = x);

        await render(
          <template>
            <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
              <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
                <field.Control @options={{FRUITS}} />
              </form.Field>
            </Form>
          </template>
        );

        await formKit().field("foo").selectNone();
        await formKit().submit();

        assert.strictEqual(data.foo, null);
      });

      test(`options() lists a worded none and the options' values, ${mode}`, async function (assert) {
        this.siteSettings.enable_new_select_controls = newControls;

        await render(
          <template>
            <Form @data={{hash foo=1}} as |form|>
              <form.Field @name="foo" @title="Fruit" @type="select" as |field|>
                <field.Control @nonePlaceholder="Any" @options={{FRUITS}} />
              </form.Field>
            </Form>
          </template>
        );

        assert.deepEqual(await formKit().field("foo").options(), [
          NO_VALUE_OPTION,
          "1",
          "2",
          "3",
        ]);
      });

      test(`select() and deselectByValue() drive a multiple field, ${mode}`, async function (assert) {
        this.siteSettings.enable_new_select_controls = newControls;
        let data = { foo: [1] };
        const mutateData = (x) => (data = x);

        await render(
          <template>
            <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
              <form.Field @name="foo" @title="Fruits" @type="select" as |field|>
                <field.Control @multiple={{true}} @options={{FRUITS}} />
              </form.Field>
            </Form>
          </template>
        );

        await formKit().field("foo").select(3);
        assert.form().field("foo").hasValue("1,3");

        await formKit().field("foo").deselectByValue(1);
        assert.form().field("foo").hasValue("3");

        await formKit().submit();
        assert.deepEqual(data.foo, [3]);
      });
    }
  }
);
