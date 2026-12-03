import { tracked } from "@glimmer/tracking";
import { render, select, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DeprecationCounter from "discourse/tests/helpers/deprecation-counter";
import {
  disableRaiseOnDeprecation,
  enableRaiseOnDeprecation,
} from "discourse/tests/helpers/raise-on-deprecation";
import DNativeSelect, {
  NO_VALUE_OPTION,
} from "discourse/ui-kit/d-native-select";
import { i18n } from "discourse-i18n";

const noop = () => {};

module("Integration | ui-kit | DNativeSelect", function (hooks) {
  setupRenderingTest(hooks);

  test("@onChange", async function (assert) {
    const handleChange = (value) => {
      assert.step(value);
    };

    await render(
      <template>
        <DNativeSelect @onChange={{handleChange}} as |s|>
          <s.Option @value="foo">The real foo</s.Option>
        </DNativeSelect>
      </template>
    );

    await select(".d-native-select", "foo");

    assert.verifySteps(["foo"]);
  });

  test("@onChange with the none option", async function (assert) {
    let changedValue = "not called";
    const handleChange = (value) => (changedValue = value);

    await render(
      <template>
        <DNativeSelect @onChange={{handleChange}} @value="foo" as |s|>
          <s.Option @value="foo">The real foo</s.Option>
        </DNativeSelect>
      </template>
    );

    await select(".d-native-select", NO_VALUE_OPTION);

    assert.strictEqual(
      changedValue,
      null,
      "emits null, so the cleared value survives JSON serialization"
    );
  });

  test("no value", async function (assert) {
    await render(<template><DNativeSelect @onChange={{noop}} /></template>);

    assert.dnativeselect().hasSelectedOption({
      value: NO_VALUE_OPTION,
      label: i18n("select_placeholder"),
    });
  });

  test("selected value", async function (assert) {
    await render(
      <template>
        <DNativeSelect @onChange={{noop}} @value="foo" as |s|>
          <s.Option @value="foo">The real foo</s.Option>
        </DNativeSelect>
      </template>
    );

    assert.dnativeselect().hasOption({
      value: NO_VALUE_OPTION,
      label: i18n("none_placeholder"),
    });

    assert.dnativeselect().hasSelectedOption({
      value: "foo",
      label: "The real foo",
    });
  });

  test("selected falsy value", async function (assert) {
    await render(
      <template>
        <DNativeSelect @onChange={{noop}} @value={{false}} as |s|>
          <s.Option @value={{false}}>The real false</s.Option>
          <s.Option @value={{true}}>The real true</s.Option>
        </DNativeSelect>
      </template>
    );

    assert.dnativeselect().hasOption({
      value: NO_VALUE_OPTION,
      label: i18n("none_placeholder"),
    });

    assert.dnativeselect().hasSelectedOption({
      value: "false",
      label: "The real false",
    });
  });

  test("keeps the selection when options are rebuilt", async function (assert) {
    const options = tracked([
      { value: "foo", label: "The real foo" },
      { value: "bar", label: "The real bar" },
    ]);

    await render(
      <template>
        <DNativeSelect @onChange={{noop}} @value="bar" as |s|>
          {{#each options.value as |option|}}
            <s.Option @value={{option.value}}>{{option.label}}</s.Option>
          {{/each}}
        </DNativeSelect>
      </template>
    );

    assert.dnativeselect().hasSelectedOption({
      value: "bar",
      label: "The real bar",
    });

    options.value = [
      { value: "baz", label: "The real baz" },
      { value: "foo", label: "The real foo" },
      { value: "bar", label: "The real bar" },
    ];
    await settled();

    assert.dnativeselect().hasSelectedOption({
      value: "bar",
      label: "The real bar",
    });
  });

  test("keeps the selection when the value is not a string", async function (assert) {
    const selectedValue = tracked(30);
    const handleChange = (value) => (selectedValue.value = value);

    await render(
      <template>
        <DNativeSelect
          @includeNone={{false}}
          @onChange={{handleChange}}
          @value={{selectedValue.value}}
          as |s|
        >
          <s.Option @value={{1}}>One</s.Option>
          <s.Option @value={{30}}>Thirty</s.Option>
          <s.Option @value={{90}}>Ninety</s.Option>
        </DNativeSelect>
      </template>
    );

    await select(".d-native-select", "90");

    assert.dnativeselect().hasSelectedOption({ value: "90", label: "Ninety" });
  });

  test("required field", async function (assert) {
    await render(
      <template>
        <DNativeSelect @includeNone={{false}} @onChange={{noop}} as |s|>
          <s.Option @value="foo">The real foo</s.Option>
        </DNativeSelect>
      </template>
    );

    assert.dnativeselect().hasNoOption(NO_VALUE_OPTION);
  });

  test("select attributes", async function (assert) {
    await render(
      <template><DNativeSelect class="test" @onChange={{noop}} /></template>
    );

    assert.dom(".d-native-select.test").exists();
  });

  test("option attributes", async function (assert) {
    await render(
      <template>
        <DNativeSelect @onChange={{noop}} as |s|>
          <s.Option class="test" @value="foo">The real foo</s.Option>
        </DNativeSelect>
      </template>
    );

    assert.dom(".d-native-select__option.test").exists();
  });
});

module("Integration | ui-kit | DNativeSelect | deprecation", function (hooks) {
  setupRenderingTest(hooks);

  const ID = "discourse.legacy-select.native-select";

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

  test("a render with the new select controls is reported once per caller", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;

    await render(
      <template>
        <DNativeSelect @onChange={{noop}} />
        <DNativeSelect @onChange={{noop}} />
      </template>
    );

    assert.strictEqual(reports(this.counterStub), 1);
  });

  test("nothing is reported with the flag off", async function (assert) {
    this.siteSettings.enable_new_select_controls = false;

    await render(<template><DNativeSelect @onChange={{noop}} /></template>);

    assert.strictEqual(reports(this.counterStub), 0);
  });
});
