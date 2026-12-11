import { findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import Dropdown from "discourse/components/form-template-field/dropdown";
import noop from "discourse/helpers/noop";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";

module(
  "Integration | Component | FormTemplateField | Dropdown",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.subject = selectKit();
    });

    test("displays translated choice labels with the original values", async function (assert) {
      const choices = ["Choice 1", "Choice 2", "Choice 3"];
      this.choices = choices;
      this.choiceLabels = new Map([["Choice 1", "Premier choix"]]);

      await render(
        <template>
          <Dropdown
            @choiceLabels={{this.choiceLabels}}
            @choices={{this.choices}}
            @onChange={{noop}}
          />
        </template>
      );
      assert
        .dom(".form-template-field__dropdown")
        .exists("a dropdown component exists");

      const dropdown = findAll(
        ".form-template-field__dropdown option:not(.form-template-field__dropdown-placeholder)"
      );
      assert.strictEqual(dropdown.length, 3, "it has 3 choices");
      assert.dom(dropdown[0]).hasValue("Choice 1").hasText("Premier choix");
      assert.dom(dropdown[1]).hasValue("Choice 2").hasText("Choice 2");
      assert
        .dom(dropdown[2])
        .hasValue("Choice 3", "has the correct name for choice 3");
    });

    test("renders a dropdown with choices and attributes", async function (assert) {
      const choices = ["Choice 1", "Choice 2", "Choice 3"];
      const attributes = {
        none_label: "Select a choice",
        filterable: true,
      };

      this.choices = choices;
      this.attributes = attributes;

      await render(
        <template>
          <Dropdown
            @attributes={{this.attributes}}
            @choices={{this.choices}}
            @onChange={{noop}}
          />
        </template>
      );
      assert
        .dom(".form-template-field__dropdown")
        .exists("a dropdown component exists");

      assert
        .dom(".form-template-field__dropdown-placeholder")
        .hasText(attributes.none_label, "None label is correct");
    });

    test("doesn't render a label when attribute is missing", async function (assert) {
      const choices = ["Choice 1", "Choice 2", "Choice 3"];
      this.choices = choices;

      await render(
        <template>
          <Dropdown @choices={{this.choices}} @onChange={{noop}} />
        </template>
      );

      assert.dom(".form-template-field__label").doesNotExist();
    });
  }
);
