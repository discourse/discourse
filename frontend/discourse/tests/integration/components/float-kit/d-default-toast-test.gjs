import { trustHTML } from "@ember/template";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import DDefaultToast from "discourse/float-kit/components/d-default-toast";
import DToastInstance from "discourse/float-kit/lib/d-toast-instance";
import noop from "discourse/helpers/noop";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

function renderToast(owner, options, close = noop()) {
  const toast = new DToastInstance(owner, options);

  return render(
    <template>
      <DDefaultToast
        @close={{close}}
        @isFront={{true}}
        @onProgressComplete={{(noop)}}
        @progressBarStyle={{trustHTML ""}}
        @toast={{toast}}
      />
    </template>
  );
}

module("Integration | Component | FloatKit | DDefaultToast", function (hooks) {
  setupRenderingTest(hooks);

  test("icon", async function (assert) {
    await renderToast(this.owner, { data: { icon: "check" } });

    assert
      .dom(".fk-d-default-toast__icon .d-icon-check")
      .exists("it renders the configured icon");
  });

  test("no icon", async function (assert) {
    await renderToast(this.owner);

    assert
      .dom(".fk-d-default-toast__icon")
      .doesNotExist("it omits the icon container");
  });

  test("progress bar", async function (assert) {
    await renderToast(this.owner, { autoClose: true, showProgressBar: true });

    assert
      .dom(".fk-d-default-toast__progress-wrapper")
      .exists("it renders the visible progress wrapper");
    assert
      .dom(".fk-d-default-toast__progress-bar")
      .exists("it renders the progress bar");
  });

  test("no progress bar", async function (assert) {
    await renderToast(this.owner, { autoClose: false, showProgressBar: true });

    assert
      .dom(".fk-d-default-toast__progress-bar")
      .doesNotExist("it omits progress when auto close is disabled");
  });

  test("title", async function (assert) {
    await renderToast(this.owner, { data: { title: "Title" } });

    assert
      .dom(".fk-d-default-toast__title")
      .hasText("Title", "it renders the title");
  });

  test("no title", async function (assert) {
    await renderToast(this.owner);

    assert.dom(".fk-d-default-toast__title").doesNotExist("it omits the title");
  });

  test("message", async function (assert) {
    await renderToast(this.owner, { data: { message: "Message" } });

    assert
      .dom(".fk-d-default-toast__description")
      .hasText("Message", "it renders the message");
  });

  test("no message", async function (assert) {
    await renderToast(this.owner);

    assert
      .dom(".fk-d-default-toast__description")
      .doesNotExist("it omits the description");
  });

  test("the primary action closes the toast before running its callback", async function (assert) {
    const action = { label: "Ok", onClick: () => assert.step("action") };
    await renderToast(this.owner, { data: { action } }, () =>
      assert.step("close")
    );

    assert
      .dom(".fk-d-default-toast__action-btn")
      .hasText("Ok", "it uses the action label");
    await click(".fk-d-default-toast__action-btn");

    assert.verifySteps(["close", "action"]);
  });

  test("cancel closes the toast before running its callback", async function (assert) {
    const cancel = { onClick: () => assert.step("cancel") };
    await renderToast(this.owner, { data: { cancel } }, () =>
      assert.step("close")
    );

    await click(".fk-d-default-toast__cancel-btn");

    assert.verifySteps(["close", "cancel"]);
  });

  test("actions can choose when to close the toast", async function (assert) {
    const data = {
      message: "Message",
      actions: [
        {
          label: "Keep",
          class: "keep",
          action: ({ data: { message } }) => assert.step(message),
        },
        { label: "Undo", class: "undo", action: ({ close }) => close() },
      ],
    };
    await renderToast(this.owner, { data }, () => assert.step("close"));

    await click(".keep");
    assert.verifySteps(
      ["Message"],
      "the first action receives the toast data and leaves it open"
    );
    await click(".undo");
    assert.verifySteps(["close"], "the second action can dismiss the toast");
  });
});
