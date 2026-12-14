import { click, render, triggerEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import Form from "discourse/components/form";
import DMenu from "discourse/float-kit/components/d-menu";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module(
  "Integration | Component | FormKit | Controls | Custom",
  function (hooks) {
    setupRenderingTest(hooks);

    test("default", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field
              @description="Bar"
              @name="foo"
              @title="Foo"
              @type="custom"
              as |field|
            >
              <field.Control>
                <input class="custom-test" />
              </field.Control>
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".form-kit__container-title").hasText("Foo (optional)");
      assert.dom(".form-kit__container-description").hasText("Bar");
    });

    test("a menu opened from the control keeps its own width", async function (assert) {
      await render(
        <template>
          <div style="position: relative; width: 1200px">
            <Form as |form|>
              <form.Field @name="more" @title="More" @type="custom" as |field|>
                <field.Control>
                  <DMenu @content="Hi" @icon="ellipsis" />
                </field.Control>
              </form.Field>
            </Form>
          </div>
        </template>
      );
      await click(".fk-d-menu__trigger");

      const control = document
        .querySelector(".form-kit__control-custom")
        .getBoundingClientRect().width;
      const menu = document
        .querySelector(".fk-d-menu")
        .getBoundingClientRect().width;
      assert.true(
        menu < control,
        `the menu fits its content (${menu}), not the control (${control})`
      );
    });

    test("a tooltip opened from the control keeps its own width", async function (assert) {
      await render(
        <template>
          <div style="position: relative; width: 1200px">
            <Form as |form|>
              <form.Field @name="hint" @title="Hint" @type="custom" as |field|>
                <field.Control>
                  <DTooltip @content="Hi" @icon="circle-info" />
                </field.Control>
              </form.Field>
            </Form>
          </div>
        </template>
      );
      await triggerEvent(".fk-d-tooltip__trigger", "pointermove");

      const control = document
        .querySelector(".form-kit__control-custom")
        .getBoundingClientRect().width;
      const tooltip = document
        .querySelector(".fk-d-tooltip__content")
        .getBoundingClientRect().width;
      assert.true(
        tooltip < control,
        `the tooltip fits its text (${tooltip}), not the control (${control})`
      );
    });
  }
);
