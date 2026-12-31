import { tracked } from "@glimmer/tracking";
import {
  click,
  render,
  rerender,
  settled,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DButton from "discourse/ui-kit/d-button";
import I18n, { i18n } from "discourse-i18n";

/**
 * Clicks the button without settling, so a test can observe what has and has
 * not run while the dispatch is still on the stack.
 */
function dispatchClick(options) {
  const event = new MouseEvent("click", {
    bubbles: true,
    cancelable: true,
    ...options,
  });
  document.querySelector(".btn").dispatchEvent(event);
  return event;
}

module("Integration | ui-kit | DButton", function (hooks) {
  setupRenderingTest(hooks);

  test("icon only button", async function (assert) {
    await render(<template><DButton tabindex="3" @icon="plus" /></template>);

    assert.dom("button.btn.btn-icon.no-text").exists("has all the classes");
    assert.dom("button .d-icon.d-icon-plus").exists("has the icon");
    assert.dom("button").hasAttribute("tabindex", "3", "has the tabindex");
  });

  test("icon and text button", async function (assert) {
    await render(
      <template><DButton @icon="plus" @label="topic.create" /></template>
    );

    assert.dom("button.btn.btn-icon-text").exists("has all the classes");
    assert.dom("button .d-icon.d-icon-plus").exists("has the icon");
    assert.dom("button span.d-button-label").exists("has the label");
  });

  test("updates icon spacing when the template toggles the label", async function (assert) {
    const label = tracked("topic.create");
    await render(
      <template><DButton @icon="plus" @label={{label.value}} /></template>
    );

    label.value = undefined;
    await rerender();
    assert.dom(".d-button-label").doesNotExist();
    assert.dom("button").hasClass("no-text");

    label.value = "topic.create";
    await rerender();
    assert.dom(".d-button-label").hasText(i18n("topic.create"));
    assert.dom("button").doesNotHaveClass("no-text");
  });

  test("form attribute", async function (assert) {
    await render(<template><DButton @form="login-form" /></template>);

    assert.dom("button[form=login-form]").exists("has the form attribute");
  });

  test("link-styled button", async function (assert) {
    await render(<template><DButton @display="link" /></template>);
    assert.dom("button.btn-link:not(.btn)").exists("has the right classes");
  });

  test("isLoading button", async function (assert) {
    const isLoading = tracked(true);

    await render(
      <template><DButton @isLoading={{isLoading.value}} /></template>
    );

    assert
      .dom("button.is-loading .loading-icon")
      .exists("has a spinner showing");
    assert.dom("button").isDisabled("while loading the button is disabled");

    isLoading.value = false;
    await rerender();

    assert
      .dom("button .loading-icon")
      .doesNotExist("doesn't have a spinner showing");
    assert.dom("button").isEnabled("while not loading the button is enabled");
  });

  test("button without isLoading attribute", async function (assert) {
    await render(<template><DButton /></template>);

    assert
      .dom("button.is-loading")
      .doesNotExist("doesn't have class is-loading");
    assert
      .dom("button .loading-icon")
      .doesNotExist("doesn't have a spinner showing");
    assert.dom("button").isNotDisabled();
  });

  test("isLoading button explicitly set to undefined state", async function (assert) {
    await render(<template><DButton @isLoading={{undefined}} /></template>);

    assert
      .dom("button.is-loading")
      .doesNotExist("doesn't have class is-loading");
    assert
      .dom("button .loading-icon")
      .doesNotExist("doesn't have a spinner showing");
    assert.dom("button").isNotDisabled();
  });

  test("disabled button", async function (assert) {
    const disabled = tracked(true);

    await render(<template><DButton @disabled={{disabled.value}} /></template>);

    assert.dom("button").isDisabled();

    disabled.value = false;
    await rerender();
    assert.dom("button").isEnabled();
  });

  test("aria-label", async function (assert) {
    I18n.translations[I18n.locale].js.test = { fooAriaLabel: "foo" };

    const ariaLabel = tracked("test.fooAriaLabel");
    const translatedAriaLabel = tracked(undefined);

    await render(
      <template>
        <DButton
          @ariaLabel={{ariaLabel.value}}
          @translatedAriaLabel={{translatedAriaLabel.value}}
        />
      </template>
    );

    assert.dom("button").hasAria("label", i18n("test.fooAriaLabel"));

    ariaLabel.value = null;
    translatedAriaLabel.value = "bar";
    await rerender();

    assert.dom("button").hasAria("label", "bar");
  });

  test("title", async function (assert) {
    I18n.translations[I18n.locale].js.test = { fooTitle: "foo" };

    const title = tracked("test.fooTitle");
    const translatedTitle = tracked(undefined);

    await render(
      <template>
        <DButton
          @title={{title.value}}
          @translatedTitle={{translatedTitle.value}}
        />
      </template>
    );

    assert.dom("button").hasAttribute("title", i18n("test.fooTitle"));

    title.value = null;
    translatedTitle.value = "bar";
    await rerender();

    assert.dom("button").hasAttribute("title", "bar");
  });

  test("label", async function (assert) {
    I18n.translations[I18n.locale].js.test = { fooLabel: "foo" };

    const label = tracked("test.fooLabel");
    const translatedLabel = tracked(undefined);

    await render(
      <template>
        <DButton
          @label={{label.value}}
          @translatedLabel={{translatedLabel.value}}
        />
      </template>
    );

    assert.dom("button .d-button-label").hasText(i18n("test.fooLabel"));

    label.value = null;
    translatedLabel.value = "bar";
    await rerender();

    assert.dom("button .d-button-label").hasText("bar");
  });

  test("aria-expanded", async function (assert) {
    const ariaExpanded = tracked(undefined);

    await render(
      <template><DButton @ariaExpanded={{ariaExpanded.value}} /></template>
    );

    assert.dom("button").doesNotHaveAria("expanded");

    ariaExpanded.value = true;
    await rerender();
    assert.dom("button").hasAria("expanded", "true");

    ariaExpanded.value = false;
    await rerender();
    assert.dom("button").hasAria("expanded", "false");

    ariaExpanded.value = "false";
    await rerender();
    assert.dom("button").doesNotHaveAria("expanded");

    ariaExpanded.value = "true";
    await rerender();
    assert.dom("button").doesNotHaveAria("expanded");
  });

  test("aria-controls", async function (assert) {
    await render(<template><DButton @ariaControls="foo-bar" /></template>);

    assert.dom("button").hasAria("controls", "foo-bar");
  });

  test("onKeyDown callback", async function (assert) {
    let foo = null;
    const onKeyDown = () => {
      foo = "bar";
    };
    const onAction = () => {
      foo = "baz";
    };

    await render(
      <template>
        <DButton @action={{onAction}} @onKeyDown={{onKeyDown}} />
      </template>
    );

    await triggerKeyEvent(".btn", "keydown", "Space");
    assert.strictEqual(foo, "bar");

    await triggerKeyEvent(".btn", "keydown", "Enter");
    assert.strictEqual(foo, "bar");
  });

  test("press Enter", async function (assert) {
    let foo = null;
    const onAction = () => {
      foo = "bar";
    };

    await render(<template><DButton @action={{onAction}} /></template>);

    await triggerKeyEvent(".btn", "keydown", "Space");
    assert.strictEqual(foo, null);

    await triggerKeyEvent(".btn", "keydown", "Enter");
    assert.strictEqual(foo, "bar");
  });

  test("@action function is triggered on click", async function (assert) {
    let foo = null;
    const onAction = () => {
      foo = "bar";
    };

    await render(<template><DButton @action={{onAction}} /></template>);

    await click(".btn");

    assert.strictEqual(foo, "bar");
  });

  module("action dispatch", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      this.calls = [];
      this.record = (...args) => this.calls.push(args);
    });

    test("dispatches @actionParam as the only argument", async function (assert) {
      const record = this.record;

      await render(
        <template><DButton @action={{record}} @actionParam="topic" /></template>
      );
      await click(".btn");

      assert.deepEqual(this.calls, [["topic"]]);
    });

    test("dispatches undefined when there is no @actionParam", async function (assert) {
      const record = this.record;

      await render(<template><DButton @action={{record}} /></template>);
      await click(".btn");

      assert.deepEqual(this.calls, [[undefined]]);
    });

    test("dispatches the event after @actionParam with @forwardEvent", async function (assert) {
      const record = this.record;

      await render(
        <template>
          <DButton
            @action={{record}}
            @actionParam="topic"
            @forwardEvent={{true}}
          />
        </template>
      );
      await click(".btn");

      assert.strictEqual(this.calls.length, 1);
      assert.strictEqual(this.calls[0][0], "topic");
      assert.true(this.calls[0][1] instanceof MouseEvent, "the click event");
    });

    test("dispatches the event for a truthy non-boolean @forwardEvent", async function (assert) {
      const record = this.record;

      await render(
        <template><DButton @action={{record}} @forwardEvent="true" /></template>
      );
      await click(".btn");

      assert.strictEqual(this.calls.length, 1);
      assert.true(this.calls[0][1] instanceof MouseEvent, "the click event");
    });

    test("dispatches to the value of an object @action", async function (assert) {
      const record = this.record;

      await render(
        <template>
          <DButton @action={{hash value=record}} @actionParam="topic" />
          <DButton
            class="forwarding"
            @action={{hash value=record}}
            @actionParam="draft"
            @forwardEvent={{true}}
          />
        </template>
      );
      await click(".btn:not(.forwarding)");
      await click(".btn.forwarding");

      assert.deepEqual(this.calls[0], ["topic"]);
      assert.strictEqual(this.calls[1][0], "draft");
      assert.true(this.calls[1][1] instanceof MouseEvent, "the click event");
    });

    test("dispatches nothing for an object @action without a value", async function (assert) {
      await render(<template><DButton @action={{hash}} /></template>);
      await click(".btn");

      assert.dom(".btn").exists("the click is handled without throwing");
    });

    test("claims the click for an @action it cannot call", async function (assert) {
      for (const uncallable of ["invalid", 7, {}]) {
        await render(<template><DButton @action={{uncallable}} /></template>);
        const event = dispatchClick();
        await settled();

        assert.true(
          event.defaultPrevented,
          `prevents the default for ${JSON.stringify(uncallable)}`
        );
      }
    });

    test("calls a function @action even when it has a value property", async function (assert) {
      const calls = [];
      const handler = () => calls.push("function");
      handler.value = () => calls.push("property");

      await render(<template><DButton @action={{handler}} /></template>);
      await click(".btn");

      assert.deepEqual(calls, ["function"]);
    });

    test("@action takes precedence over @route", async function (assert) {
      const transitionTo = sinon.stub(
        this.owner.lookup("service:router"),
        "transitionTo"
      );
      const record = this.record;

      await render(
        <template>
          <DButton @action={{record}} @route="discovery.latest" />
        </template>
      );
      await click(".btn");

      assert.deepEqual(this.calls, [[undefined]], "runs the action");
      assert.false(transitionTo.called, "does not navigate");
    });

    for (const modifier of ["metaKey", "ctrlKey", "shiftKey"]) {
      test(`leaves a ${modifier} click on an @href button to the browser`, async function (assert) {
        const record = this.record;
        let interceptedByButton;
        // Stops the browser opening a tab during the test run.
        const preventNavigation = (event) => {
          interceptedByButton = event.defaultPrevented;
          event.preventDefault();
        };

        await render(
          <template>
            <div class="container">
              <DButton @action={{record}} @href="/chat" />
            </div>
          </template>
        );

        document
          .querySelector(".container")
          .addEventListener("click", preventNavigation);
        dispatchClick({ [modifier]: true });
        await settled();

        assert.false(interceptedByButton, "the browser can follow the link");
        assert.deepEqual(this.calls, [], "does not run the action");
      });
    }

    test("leaves Ctrl+Enter on an @href button to the browser", async function (assert) {
      const record = this.record;

      await render(
        <template><DButton @action={{record}} @href="/chat" /></template>
      );
      const event = new KeyboardEvent("keydown", {
        key: "Enter",
        ctrlKey: true,
        bubbles: true,
        cancelable: true,
      });
      document.querySelector(".btn").dispatchEvent(event);
      await settled();

      assert.false(event.defaultPrevented, "the browser can follow the link");
      assert.deepEqual(this.calls, [], "does not run the action");
    });

    test("runs the action for a plain click on an @href button", async function (assert) {
      const record = this.record;

      await render(
        <template><DButton @action={{record}} @href="/chat" /></template>
      );
      const event = dispatchClick();
      await settled();

      assert.true(event.defaultPrevented, "the link is not followed");
      assert.deepEqual(this.calls, [[undefined]]);
    });

    test("runs the action for a modified click without @href", async function (assert) {
      const record = this.record;

      await render(<template><DButton @action={{record}} /></template>);
      await click(".btn", { ctrlKey: true });

      assert.deepEqual(this.calls, [[undefined]]);
    });

    test("dispatches after the click on most platforms", async function (assert) {
      sinon.stub(capabilities, "isIOS").value(false);
      const record = this.record;

      await render(<template><DButton @action={{record}} /></template>);
      document.querySelector(".btn").click();

      assert.deepEqual(this.calls, [], "deferred past the click");
      await settled();
      assert.deepEqual(this.calls, [[undefined]]);
    });

    test("dispatches during the click on iOS", async function (assert) {
      sinon.stub(capabilities, "isIOS").value(true);
      const record = this.record;

      await render(
        <template><DButton @action={{record}} @actionParam="topic" /></template>
      );
      document.querySelector(".btn").click();

      assert.deepEqual(this.calls, [["topic"]], "not deferred on iOS");
    });

    test("@action object form is triggered on click", async function (assert) {
      // A method, not an arrow: an extracted-reference call would lose `this`
      // and leave `seen` on the object untouched.
      const handler = {
        seen: null,
        value(param) {
          this.seen = param;
        },
      };

      await render(
        <template>
          <DButton @action={{handler}} @actionParam="param" />
        </template>
      );

      await click(".btn");

      assert.strictEqual(
        handler.seen,
        "param",
        "invokes value() as a method, so it keeps its receiver"
      );
    });

    test("@action object form resolves value at invocation time", async function (assert) {
      sinon.stub(capabilities, "isIOS").get(() => false);

      const calls = [];
      const handler = { value: () => calls.push("original") };

      await render(<template><DButton @action={{handler}} /></template>);

      dispatchClick();
      // Swapped after dispatch but before the deferred run: the replacement wins
      // only if the lookup happens when the handler actually runs.
      handler.value = () => calls.push("replacement");

      await settled();

      assert.deepEqual(calls, ["replacement"], "reads .value when it runs");
    });

    test("@immediate runs the action inside the click dispatch", async function (assert) {
      sinon.stub(capabilities, "isIOS").get(() => false);

      let ran = false;
      const handler = () => (ran = true);

      await render(
        <template><DButton @action={{handler}} @immediate={{true}} /></template>
      );

      assert.false(ran, "has not run before anything was dispatched");

      dispatchClick();

      assert.true(
        ran,
        "runs before the dispatch returns, so transient user activation survives"
      );

      await settled();
    });

    test("@immediate forwards the event when asked", async function (assert) {
      sinon.stub(capabilities, "isIOS").get(() => false);

      const received = [];
      const handler = (...args) => received.push(args);

      await render(
        <template>
          <DButton
            @action={{handler}}
            @forwardEvent={{true}}
            @immediate={{true}}
          />
        </template>
      );

      const dispatched = dispatchClick();

      assert.strictEqual(received.length, 1, "runs exactly once");
      assert.strictEqual(
        received[0][1],
        dispatched,
        "receives the very event that was dispatched, not merely an Event"
      );

      await settled();

      assert.strictEqual(
        received.length,
        1,
        "and does not run again on settle"
      );
    });

    for (const isIOS of [false, true]) {
      for (const immediate of [false, true]) {
        for (const type of ["click", "keydown"]) {
          test(`forwards the original ${type} event and @actionParam (iOS=${isIOS}, @immediate=${immediate})`, async function (assert) {
            sinon.stub(capabilities, "isIOS").get(() => isIOS);

            const calls = [];
            const param = { marker: true };
            const handler = (value, event) =>
              calls.push({ value, event, phase: event.eventPhase });

            await render(
              <template>
                <DButton
                  @action={{handler}}
                  @actionParam={{param}}
                  @forwardEvent={{true}}
                  @immediate={{immediate}}
                />
              </template>
            );

            const event =
              type === "click"
                ? new MouseEvent(type, { bubbles: true, cancelable: true })
                : new KeyboardEvent(type, {
                    key: "Enter",
                    bubbles: true,
                    cancelable: true,
                  });
            document.querySelector(".btn").dispatchEvent(event);

            const runsInDispatch = isIOS || immediate;
            assert.strictEqual(calls.length, runsInDispatch ? 1 : 0);
            assert.true(event.defaultPrevented, "claims the event");

            await settled();

            assert.strictEqual(calls.length, 1, "runs exactly once");
            assert.strictEqual(calls[0].event, event, "the same event object");
            assert.strictEqual(calls[0].value, param, "the same param object");
            assert.strictEqual(
              calls[0].phase,
              runsInDispatch ? Event.AT_TARGET : Event.NONE,
              "runs in the listener, or after the dispatch has finished"
            );
          });
        }
      }
    }
  });

  test("ellipses", async function (assert) {
    await render(
      <template>
        <DButton @ellipsis={{true}} @translatedLabel="test label" />
      </template>
    );

    assert.dom(".d-button-label").hasText("test label…");
  });

  test("suffix icon", async function (assert) {
    await render(
      <template>
        <DButton @suffixIcon="angle-right" @translatedLabel="Open menu" />
      </template>
    );

    assert
      .dom("button .d-button__suffix-icon")
      .exists("has the suffix icon wrapper");
    assert
      .dom("button .d-button__suffix-icon .d-icon-angle-right")
      .exists("has the suffix icon");
  });
});
