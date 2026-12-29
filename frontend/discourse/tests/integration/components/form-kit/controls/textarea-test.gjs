import { tracked } from "@glimmer/tracking";
import { find, render, settled, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import Form from "discourse/components/form";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { settledAfterFrame } from "discourse/tests/helpers/qunit-helpers";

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

    test("reports the initial width and ignores height-only changes", async function (assert) {
      const widths = [];
      const onWidthChange = (width) => widths.push(width);
      const listener = tracked(onWidthChange);

      await render(
        <template>
          <Form as |form|>
            <form.Field @name="foo" @title="Foo" @type="textarea" as |field|>
              <field.Control @onControlWidthChange={{listener.value}} />
            </form.Field>
          </Form>
        </template>
      );

      const textarea = find(".form-kit__control-textarea");
      const initial = textarea.offsetWidth;
      await waitUntil(() => widths.length > 0);
      textarea.style.height = "234px";
      await settledAfterFrame();
      assert.deepEqual(
        widths,
        [initial],
        "height alone does not change the width"
      );

      textarea.style.setProperty("width", "250px", "important");
      await waitUntil(() => widths.at(-1) !== initial);
      assert.deepEqual(
        widths,
        [initial, textarea.offsetWidth],
        "a new width is reported once"
      );

      listener.value = undefined;
      await settled();
      listener.value = onWidthChange;
      await waitUntil(() => widths.length === 3);
      assert.strictEqual(
        widths.at(-1),
        textarea.offsetWidth,
        "reconnecting reports the current width"
      );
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
