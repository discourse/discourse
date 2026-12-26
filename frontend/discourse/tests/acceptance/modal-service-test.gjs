import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import {
  click,
  settled,
  triggerKeyEvent,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { registerTemporaryModule } from "discourse/tests/helpers/temporary-module-helper";
import DModal, {
  CLOSE_INITIATED_BY_BUTTON,
  CLOSE_INITIATED_BY_CLICK_OUTSIDE,
  CLOSE_INITIATED_BY_ESC,
  CLOSE_INITIATED_BY_MODAL_SHOW,
} from "discourse/ui-kit/d-modal";

class MyModalClass extends Component {
  <template>
    <DModal
      class="service-modal"
      @closeModal={{@closeModal}}
      @title="Hello World"
    >
      Modal content is
      {{@model.text}}
      <button
        class="custom-data"
        type="button"
        {{on "click" this.closeWithCustomData}}
      ></button>
    </DModal>
  </template>

  @action
  closeWithCustomData() {
    this.args.closeModal({ hello: "world" });
  }
}

acceptance("Modal service: component-based API", function () {
  test("displays correctly", async function (assert) {
    await visit("/");

    assert.dom(".d-modal").doesNotExist("there is no modal at first");

    const modalService = getOwner(this).lookup("service:modal");

    let promise = modalService.show(MyModalClass, {
      model: { text: "working" },
    });
    await settled();
    assert.dom(".d-modal").exists("modal should appear");

    assert.dom(".d-modal__title-text").hasText("Hello World");
    assert.dom(".d-modal .d-modal__body").hasText("Modal content is working");

    await click(".d-modal__backdrop");
    assert.dom(".d-modal").doesNotExist("disappears on click outside");
    assert.deepEqual(
      await promise,
      { initiatedBy: CLOSE_INITIATED_BY_CLICK_OUTSIDE },
      "promise resolves with correct initiator"
    );

    promise = modalService.show(MyModalClass, { model: { text: "working" } });
    await settled();
    assert.dom(".d-modal").exists("modal reappears");

    await triggerKeyEvent("#main-outlet", "keydown", "Escape");
    assert.dom(".d-modal").doesNotExist("disappears on escape");
    assert.deepEqual(
      await promise,
      { initiatedBy: CLOSE_INITIATED_BY_ESC },
      "promise resolves with correct initiator"
    );

    promise = modalService.show(MyModalClass, { model: { text: "working" } });
    await settled();
    assert.dom(".d-modal").exists("modal reappears");

    await click(".d-modal .modal-close");
    assert.dom(".d-modal").doesNotExist("disappears when close button clicked");
    assert.deepEqual(
      await promise,
      { initiatedBy: CLOSE_INITIATED_BY_BUTTON },
      "promise resolves with correct initiator"
    );

    promise = modalService.show(MyModalClass, { model: { text: "working" } });
    await settled();
    assert.dom(".d-modal").exists("modal reappears");

    await click(".d-modal .modal-close");
    assert.dom(".d-modal").doesNotExist("disappears when close button clicked");
    assert.deepEqual(
      await promise,
      { initiatedBy: CLOSE_INITIATED_BY_BUTTON },
      "promise resolves with correct initiator"
    );

    promise = modalService.show(MyModalClass, { model: { text: "first" } });
    await settled();
    assert.dom(".d-modal").exists("modal reappears");

    modalService.show(MyModalClass, { model: { text: "second" } });
    await settled();
    assert
      .dom(".d-modal .d-modal__body")
      .hasText("Modal content is second", "new modal replaces old");
    assert.deepEqual(
      await promise,
      { initiatedBy: CLOSE_INITIATED_BY_MODAL_SHOW },
      "first modal promise resolves with correct initiator"
    );
  });

  test("lifecycle hooks and arguments", async function (assert) {
    await visit("/");

    const events = [];

    class ModalWithLifecycleHooks extends MyModalClass {
      constructor() {
        super(...arguments);
        events.push(`constructor: ${this.args.model?.data}`);
      }

      willDestroy() {
        events.push(`willDestroy: ${this.args.model?.data}`);
      }
    }

    const modalService = getOwner(this).lookup("service:modal");

    modalService.show(ModalWithLifecycleHooks, {
      model: { data: "argumentValue" },
    });
    await settled();

    assert.deepEqual(
      events,
      ["constructor: argumentValue"],
      "constructor called with args available"
    );

    modalService.close();
    await settled();

    assert.deepEqual(
      events,
      ["constructor: argumentValue", "willDestroy: argumentValue"],
      "constructor called with args available"
    );
  });

  test("alongside declarative modals", async function (assert) {
    const showDeclarativeModal = tracked(undefined);
    const closeModal = () => (showDeclarativeModal.value = false);

    const MyConnector = <template>
      {{#if showDeclarativeModal.value}}
        <DModal
          class="declarative-modal"
          @closeModal={{closeModal}}
          @title="Declarative modal"
        >
          <span class="declarative-modal-content">Declarative modal content</span>
        </DModal>
      {{/if}}
    </template>;

    registerTemporaryModule(
      "discourse/plugins/my-plugin/connectors/below-footer/connector-name",
      MyConnector
    );

    await visit("/");

    const modalService = getOwner(this).lookup("service:modal");

    modalService.show(MyModalClass);
    await settled();
    assert.dom(".d-modal.service-modal").exists("modal should appear");

    showDeclarativeModal.value = true;
    await settled();
    assert
      .dom(".d-modal.declarative-modal")
      .exists("declarative modal should appear");
    assert.dom(".d-modal.service-modal").exists("service modal should remain");

    await click(".d-modal.declarative-modal .modal-close");
    assert
      .dom(".d-modal.declarative-modal")
      .doesNotExist("declarative modal should close");
    assert.dom(".d-modal.service-modal").exists("service modal should remain");

    await click(".d-modal.service-modal .modal-close");
    assert.dom(".d-modal").doesNotExist("all modals closed");
  });

  test("refocuses trigger element on close", async function (assert) {
    await visit("/");

    const modalService = getOwner(this).lookup("service:modal");

    await click(".header-sidebar-toggle button");
    const triggerElement = document.activeElement;

    modalService.show(MyModalClass, { model: { text: "working" } });
    await settled();
    assert.dom(".d-modal").exists();

    await click(".d-modal .modal-close");
    assert.dom(".d-modal").doesNotExist();
    assert.strictEqual(
      document.activeElement,
      triggerElement,
      "focus returns to trigger element"
    );
  });

  test("does not error when trigger element is removed from DOM", async function (assert) {
    await visit("/");

    const modalService = getOwner(this).lookup("service:modal");

    const button = document.createElement("button");
    button.className = "temporary-trigger";
    document.body.appendChild(button);
    button.focus();

    modalService.show(MyModalClass, { model: { text: "working" } });
    await settled();
    assert.dom(".d-modal").exists();

    button.remove();

    await click(".d-modal .modal-close");
    assert.dom(".d-modal").doesNotExist();
  });

  test("loads a modal from a function that imports it", async function (assert) {
    await visit("/");

    const modalService = getOwner(this).lookup("service:modal");

    const promise = modalService.show(async () => ({ default: MyModalClass }), {
      model: { text: "loaded" },
    });
    await settled();

    assert.dom(".d-modal .d-modal__body").hasText("Modal content is loaded");

    await click(".custom-data");
    assert.deepEqual(await promise, { hello: "world" });
  });

  test("shows a loading modal until a slow modal loads", async function (assert) {
    await visit("/");

    const modalService = getOwner(this).lookup("service:modal");

    let resolveLoad;
    modalService.show(() => new Promise((resolve) => (resolveLoad = resolve)), {
      model: { text: "loaded" },
    });

    await waitUntil(() => document.querySelector(".d-modal--loading"));
    assert.dom(".d-modal--loading .spinner").exists("shows a spinner");

    resolveLoad({ default: MyModalClass });
    await settled();

    assert.dom(".d-modal--loading").doesNotExist();
    assert.dom(".d-modal .d-modal__body").hasText("Modal content is loaded");
    assert
      .dom(".modal-container")
      .hasClass("--replaces-placeholder", "skips the second entrance");
  });

  test("ignores a modal that loads after it was closed", async function (assert) {
    await visit("/");

    const modalService = getOwner(this).lookup("service:modal");

    let resolveLoad;
    const promise = modalService.show(
      () => new Promise((resolve) => (resolveLoad = resolve))
    );

    await waitUntil(() => document.querySelector(".d-modal--loading"));
    // Not awaited: `click` waits for the pending load to settle.
    const clicked = click(".d-modal--loading .modal-close");

    assert.deepEqual(await promise, {
      initiatedBy: CLOSE_INITIATED_BY_BUTTON,
    });

    resolveLoad({ default: MyModalClass });
    await clicked;

    assert.dom(".d-modal").doesNotExist();
  });

  test("shows an error when the modal fails to load", async function (assert) {
    await visit("/");

    const modalService = getOwner(this).lookup("service:modal");

    const promise = modalService.show(() =>
      Promise.reject(new Error("failed to load"))
    );
    await settled();

    assert.dom(".d-modal--load-error .alert-error").exists();

    await click(".d-modal--load-error .modal-close");
    assert.deepEqual(await promise, {
      initiatedBy: CLOSE_INITIATED_BY_BUTTON,
    });
  });

  // (See also, `tests/integration/component/d-modal-test.js`)
});
