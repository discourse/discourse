import { find, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";

module(
  "Integration | Component | FormKit | Controls | Textarea",
  function (hooks) {
    setupRenderingTest(hooks);

    test("default", async function (assert) {
      let data = { foo: null };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @data={{data}} @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="textarea" as |field|>
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      assert.deepEqual(data, { foo: null });
      assert.form().field("foo").hasValue("");

      await formKit().field("foo").fillIn("bar");

      assert.form().field("foo").hasValue("bar");

      await formKit().submit();

      assert.deepEqual(data, { foo: "bar" });
    });

    test("reports the textarea width when resizing is disabled", async function (assert) {
      let width;
      const onWidthChange = (value) => (width = value);
      await render(
        <template>
          <Form as |form|>
            <form.Field @name="foo" @title="Foo" @type="textarea" as |field|>
              <field.Control
                @noResize={{true}}
                @onControlWidthChange={{onWidthChange}}
              />
            </form.Field>
          </Form>
        </template>
      );

      await waitUntil(() => width !== undefined);
      const textarea = find(".form-kit__control-textarea");
      assert.strictEqual(
        width,
        textarea.offsetWidth,
        "reports the rendered width"
      );
      assert.dom(textarea).hasClass("--no-resize", "disables manual resizing");
    });

    test("when disabled", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field
              @disabled={{true}}
              @name="foo"
              @title="Foo"
              @type="textarea"
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      assert.dom(".form-kit__control-textarea").hasAttribute("disabled");
    });

    test("dynamically updates textarea value", async function (assert) {
      let formApi;
      const registerApi = (api) => (formApi = api);

      await render(
        <template>
          <Form
            @data={{hash content="initial value"}}
            @onRegisterApi={{registerApi}}
            as |form|
          >
            <form.Field
              @name="content"
              @title="Content"
              @type="textarea"
              as |field|
            >
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      assert.form().field("content").hasValue("initial value");
      assert.dom(".form-kit__control-textarea").hasValue("initial value");

      // Dynamically update the value through the form API
      formApi.set("content", "updated value");
      await settled();

      assert.form().field("content").hasValue("updated value");
      assert.dom(".form-kit__control-textarea").hasValue("updated value");

      // Update to empty string
      formApi.set("content", "");
      await settled();

      assert.form().field("content").hasValue("");
      assert.dom(".form-kit__control-textarea").hasValue("");

      // Update to another value
      formApi.set("content", "final value");
      await settled();

      assert.form().field("content").hasValue("final value");
      assert.dom(".form-kit__control-textarea").hasValue("final value");
    });

    test("Ctrl/Cmd + Enter submits the form", async function (assert) {
      let data = { foo: null };
      const mutateData = (x) => (data = x);

      await render(
        <template>
          <Form @onSubmit={{mutateData}} as |form|>
            <form.Field @name="foo" @title="Foo" @type="textarea" as |field|>
              <field.Control />
            </form.Field>
          </Form>
        </template>
      );

      await formKit().field("foo").fillIn("bar");
      await formKit().field("foo").triggerEvent("keydown", {
        key: "Enter",
        ctrlKey: true,
      });
      await settled();

      assert.deepEqual(data, { foo: "bar" });
    });

    test("@height", async function (assert) {
      await render(
        <template>
          <Form as |form|>
            <form.Field @name="foo" @title="Foo" @type="textarea" as |field|>
              <field.Control @height={{42}} />
            </form.Field>
          </Form>
        </template>
      );

      assert
        .dom(".form-kit__control-textarea")
        .hasAttribute("style", "height: 42px");
    });
  }
);
