import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import {
  click,
  fillIn,
  find,
  focus,
  render,
  settled,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import A11yLiveRegions from "discourse/components/a11y/live-regions";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import DMenu from "discourse/float-kit/components/d-menu";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import FloatKitCloseOnEscape from "discourse/float-kit/modifiers/close-on-escape";
import noop from "discourse/helpers/noop";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DTextField from "discourse/ui-kit/d-text-field";
import DTextarea from "discourse/ui-kit/d-textarea";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectList from "discourse/ui-kit/select/d-select-list";

const FRUITS = [
  { id: 1, name: "Apple" },
  { id: 2, name: "Banana" },
];

module("Integration | ui-kit | DModal", function (hooks) {
  setupRenderingTest(hooks);

  test("opening a second select keeps focus on it", async function (assert) {
    const onChange = () => {};
    await render(
      <template>
        <DModal @inline={{true}} @title="Manage">
          <:body>
            <DSelect
              class="first-select"
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{FRUITS}}
              @value={{(array)}}
            />
            <DSelect
              class="second-select"
              @multiple={{true}}
              @onChange={{onChange}}
              @options={{FRUITS}}
              @value={{(array)}}
            />
          </:body>
        </DModal>
      </template>
    );

    const second = dSelect(".second-select");
    await click(second.combobox());

    assert
      .dom(second.combobox())
      .isFocused("focus stays on the select that was opened");
    assert
      .dom(".second-select")
      .hasAttribute("aria-expanded", "true", "the second select opened");
  });

  test("title and subtitle", async function (assert) {
    await render(
      <template>
        <DModal
          @inline={{true}}
          @subtitle="Modal Subtitle"
          @title="Modal Title"
        />
      </template>
    );
    assert.dom(".d-modal .d-modal__title-text").hasText("Modal Title");
    assert.dom(".d-modal .d-modal__subtitle-text").hasText("Modal Subtitle");
  });

  test("modal-name-oracle: title references respect header visibility", async function (assert) {
    await render(
      <template>
        <DModal
          @hideHeader={{true}}
          @inline={{true}}
          @title="admin.search.modal_title"
        />
      </template>
    );

    assert
      .dom(".d-modal[role='dialog']")
      .exists("the hidden-header dialog renders");
    assert.dom(".d-modal__header").doesNotExist("the header is not rendered");
    assert
      .dom(".d-modal[role='dialog']")
      .doesNotHaveAttribute(
        "aria-labelledby",
        "a hidden-header dialog does not reference an unrendered title"
      );

    await render(
      <template>
        <DModal @hideHeader={{false}} @inline={{true}} @title="Modal Title" />
      </template>
    );

    assert
      .dom(".d-modal[role='dialog']")
      .hasAttribute(
        "aria-labelledby",
        "discourse-modal-title",
        "a visible-header dialog retains its title reference"
      );
    assert
      .dom(".d-modal__header .d-modal__title-text")
      .hasText("Modal Title", "the visible header renders the title");
    assert.strictEqual(
      document.getElementById(
        find(".d-modal[role='dialog']").getAttribute("aria-labelledby")
      ),
      find(".d-modal__header .d-modal__title-text"),
      "the visible-header dialog's label reference resolves to its rendered title"
    );
  });

  test("named blocks", async function (assert) {
    await render(
      <template>
        <DModal @inline={{true}}>
          <:aboveHeader>aboveHeaderContent</:aboveHeader>
          <:headerAboveTitle>headerAboveTitleContent</:headerAboveTitle>
          <:headerBelowTitle>headerBelowTitleContent</:headerBelowTitle>
          <:belowHeader>belowHeaderContent</:belowHeader>
          <:body>bodyContent</:body>
          <:footer>footerContent</:footer>
          <:belowFooter>belowFooterContent</:belowFooter>
        </DModal>
      </template>
    );

    assert.dom(".d-modal").includesText("aboveHeaderContent");
    assert.dom(".d-modal").includesText("headerAboveTitleContent");
    assert.dom(".d-modal").includesText("headerBelowTitleContent");
    assert.dom(".d-modal").includesText("belowHeaderContent");
    assert.dom(".d-modal").includesText("bodyContent");
    assert.dom(".d-modal").includesText("footerContent");
    assert.dom(".d-modal").includesText("belowFooterContent");
  });

  test("headerPrimaryAction block", async function (assert) {
    await render(
      <template>
        <DModal @inline={{true}} @title="test">
          <:headerPrimaryAction
          >headerPrimaryActionContent</:headerPrimaryAction>
        </DModal>
      </template>
    );

    assert.dom(".d-modal").doesNotIncludeText("headerPrimaryActionContent");

    await render(
      <template>
        <DModal @closeModal={{noop}} @inline={{true}} @title="test">
          <:headerPrimaryAction
          >headerPrimaryActionContent</:headerPrimaryAction>
        </DModal>
      </template>
    );

    assert.dom(".d-modal").doesNotIncludeText("headerPrimaryActionContent");

    forceMobile();

    await render(
      <template>
        <DModal @closeModal={{noop}} @inline={{true}} @title="test">
          <:headerPrimaryAction
          >headerPrimaryActionContent</:headerPrimaryAction>
        </DModal>
      </template>
    );

    assert.dom(".d-modal").includesText("headerPrimaryActionContent");
    assert.dom(".d-modal__dismiss-action-button").exists();

    await render(
      <template>
        <DModal @inline={{true}} @title="test">
          <:headerPrimaryAction
          >headerPrimaryActionContent</:headerPrimaryAction>
        </DModal>
      </template>
    );

    assert.dom(".d-modal__dismiss-action-button").doesNotExist();
  });

  test("flash", async function (assert) {
    await render(
      <template><DModal @flash="Some message" @inline={{true}} /></template>
    );
    assert.dom(".d-modal .alert").hasText("Some message");
    assert
      .dom("#modal-alert")
      .doesNotHaveAttribute("role", "announces through the a11y service only");
    assert.deepEqual(
      this.owner
        .lookup("service:a11y")
        .announcementHistory.map(({ text, type }) => ({ text, type })),
      [{ text: "Some message", type: "assertive" }],
      "announces an untyped modal flash assertively"
    );
  });

  test("flash type", async function (assert) {
    await render(
      <template>
        <DModal @flash="Some message" @flashType="success" @inline={{true}} />
      </template>
    );
    assert.dom(".d-modal .alert").hasClass("alert-success");
    assert.deepEqual(
      this.owner
        .lookup("service:a11y")
        .announcementHistory.map(({ text, type }) => ({ text, type })),
      [{ text: "Some message", type: "polite" }],
      "announces a non-error modal flash politely"
    );
  });

  test("flashAnnounce can silence modal flash announcements", async function (assert) {
    await render(
      <template>
        <DModal
          @flash="Quiet notice"
          @flashAnnounce={{false}}
          @inline={{true}}
        />
      </template>
    );
    assert.dom(".d-modal .alert").hasText("Quiet notice");
    assert.deepEqual(
      this.owner.lookup("service:a11y").announcementHistory,
      [],
      "stays silent when @flashAnnounce is false"
    );
  });

  test("dismissable", async function (assert) {
    class TestState {
      @tracked dismissable;

      @action
      closeModal() {
        this.closeModalCalled = true;
      }
    }
    const testState = new TestState();
    testState.dismissable = false;

    await render(
      <template>
        <DModal
          @closeModal={{testState.closeModal}}
          @dismissable={{testState.dismissable}}
          @inline={{true}}
        />
      </template>
    );

    assert
      .dom(".d-modal .modal-close")
      .doesNotExist("close button is not shown when dismissable=false");

    testState.dismissable = true;
    await settled();
    assert
      .dom(".d-modal .modal-close")
      .exists("close button is visible when dismissable=true");

    await click(".d-modal .modal-close");
    assert.true(
      testState.closeModalCalled,
      "closeModal is called when close button clicked"
    );
  });

  test("opens and closes without waiting for its animations in tests", async function (assert) {
    forceMobile();
    const slow = document.createElement("style");
    slow.textContent =
      ".d-modal__container { animation-duration: 9s !important; }";
    document.head.appendChild(slow);
    let closed = false;
    const closeModal = () => (closed = true);

    try {
      let started = performance.now();
      await render(
        <template>
          <DModal @closeModal={{closeModal}} @inline={{true}} />
        </template>
      );
      assert.true(
        performance.now() - started < 1000,
        "opening does not wait for the entering animation"
      );

      started = performance.now();
      await click(".d-modal .modal-close");
      assert.true(closed, "the modal closes");
      assert.true(
        performance.now() - started < 1000,
        "closing does not wait for the exiting animation"
      );
    } finally {
      slow.remove();
    }
  });

  test("beforeClose can abort closing", async function (assert) {
    let allowClose = false;
    const closeModal = () => assert.step("closeModal");
    const beforeClose = ({ initiatedBy }) => {
      assert.strictEqual(initiatedBy, "initiatedByCloseButton");
      assert.step("beforeClose");
      return allowClose;
    };

    await render(
      <template>
        <DModal
          @beforeClose={{beforeClose}}
          @closeModal={{closeModal}}
          @inline={{true}}
        />
      </template>
    );

    await click(".d-modal .modal-close");
    assert.verifySteps(
      ["beforeClose"],
      "closeModal is not called when beforeClose returns false"
    );

    allowClose = true;
    await click(".d-modal .modal-close");
    assert.verifySteps(
      ["beforeClose", "closeModal"],
      "closeModal is called when beforeClose returns true"
    );
  });

  test("header and body classes", async function (assert) {
    await render(
      <template>
        <DModal
          @bodyClass="my-body-class"
          @headerClass="my-header-class"
          @inline={{true}}
          @title="Hello world"
        />
      </template>
    );

    assert.dom(".d-modal .d-modal__header").hasClass("my-header-class");
    assert.dom(".d-modal .d-modal__body").hasClass("my-body-class");
  });

  test("as a form", async function (assert) {
    let submittedFormData;
    const handleSubmit = (event) => {
      event.preventDefault();
      submittedFormData = new FormData(event.currentTarget);
    };

    await render(
      <template>
        <DModal @inline={{true}} @tagName="form" {{on "submit" handleSubmit}}>
          <:body>
            <input name="name" type="text" value="John Doe" />
          </:body>
          <:footer>
            <button type="submit">Submit</button>
          </:footer>
        </DModal>
      </template>
    );

    assert.dom("form.d-modal").exists();
    await click(".d-modal button[type=submit]");
    assert.deepEqual(submittedFormData.get("name"), "John Doe");
  });

  test("default action on enter", async function (assert) {
    let actionCalled = false;
    const someAction = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <input class="body-input" type="text" />
            <input aria-autocomplete="list" class="plain-input" type="text" />
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{someAction}}
              @translatedLabel="Perform action"
            />
          </:footer>
        </DModal>
      </template>
    );

    // From a text input rather than the body element. The modal autofocuses, so
    // with nothing else focusable the focus would land on the footer button
    // itself, where Enter belongs to that button rather than to the modal.
    await focus(".body-input");
    await triggerKeyEvent(".body-input", "keydown", "Enter");

    assert.true(actionCalled, "pressing enter triggers the default button");

    // `aria-autocomplete` alone doesn't make a field a select's search.
    actionCalled = false;
    await focus(".plain-input");
    await triggerKeyEvent(".plain-input", "keydown", "Enter");

    assert.true(actionCalled, "an input with `aria-autocomplete` submits too");
  });

  test("enter with nothing focusable in the body is left to the autofocused button", async function (assert) {
    let calls = 0;
    const someAction = () => {
      calls++;
    };

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <p class="body-text">Nothing focusable here.</p>
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{someAction}}
              @translatedLabel="Perform action"
            />
          </:footer>
        </DModal>
      </template>
    );

    assert
      .dom(document.activeElement)
      .hasClass(
        "btn-primary",
        "with nothing focusable in the body, the modal autofocuses the footer button"
      );

    // Captured on the footer rather than the document: the modal listens on the
    // root in the capture phase, so this runs after it and before the button's
    // own handler, which prevents the default itself.
    let defaultPrevented = null;
    const footer = find(".d-modal__footer");
    const observe = (event) => {
      defaultPrevented = event.defaultPrevented;
    };
    footer.addEventListener("keydown", observe, { capture: true });
    try {
      await triggerKeyEvent(".btn-primary", "keydown", "Enter");
    } finally {
      footer.removeEventListener("keydown", observe, { capture: true });
    }

    // The focused button acts on Enter itself. The modal clicking it as well
    // would run the action twice, and swallowing the key would stop it running
    // at all.
    assert.strictEqual(
      calls,
      1,
      "the focused button runs its action exactly once"
    );
    assert.false(
      defaultPrevented,
      "and the modal leaves the key alone rather than claiming it"
    );
  });

  test("enter on a focused button triggers that button, not the default action", async function (assert) {
    const calls = [];
    const onBody = () => calls.push("body");
    const onFooter = () => calls.push("footer");

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <DButton
              class="body-button"
              @action={{onBody}}
              @translatedLabel="Body action"
            />
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{onFooter}}
              @translatedLabel="Perform action"
            />
          </:footer>
        </DModal>
      </template>
    );

    await focus(".body-button");
    await triggerKeyEvent(".body-button", "keydown", "Enter");

    // The modal listens on the document in the capture phase, so it sees Enter
    // before the button does. Without an exemption it submits the modal out from
    // under any body control a keyboard user is standing on.
    assert.deepEqual(
      calls,
      ["body"],
      "the focused button runs its own action and the modal is not submitted"
    );
  });

  module("with a dialog above it", function (dialogHooks) {
    dialogHooks.beforeEach(async function () {
      this.calls = [];
      const track = (name) => () => this.calls.push(name);

      await render(
        <template>
          <DialogHolder />
          <DModal @closeModal={{track "modal closed"}} @inline={{true}}>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{track "modal submitted"}}
                @translatedLabel="Submit"
              />
            </:footer>
          </DModal>
        </template>
      );

      this.owner.lookup("service:dialog").confirm({
        message: "Are you sure?",
        didConfirm: track("confirmed"),
        didCancel: track("cancelled"),
      });
      await settled();
    });

    test("enter activates the focused dialog button", async function (assert) {
      await focus(".dialog-footer .btn-primary");
      await triggerKeyEvent(".dialog-footer .btn-primary", "keydown", "Enter");

      assert.deepEqual(this.calls, ["confirmed"]);
    });

    test("enter elsewhere in the dialog does not submit the modal", async function (assert) {
      await focus(".dialog-container");
      await triggerKeyEvent(".dialog-container", "keydown", "Enter");

      assert.deepEqual(this.calls, []);
    });

    test("escape closes the dialog and leaves the modal open", async function (assert) {
      await focus(".dialog-footer .btn-primary");
      await triggerKeyEvent(".dialog-footer .btn-primary", "keydown", "Escape");

      assert.dom(".dialog-content").doesNotExist();
      assert.deepEqual(this.calls, ["cancelled"]);
    });

    test("tab stays within the dialog", async function (assert) {
      await focus(".dialog-footer .btn-default");
      await triggerKeyEvent(".dialog-footer .btn-default", "keydown", "Tab");

      assert.dom(".dialog-footer .btn-primary").isFocused("it wraps around");
    });
  });

  test("enter on a focused link is left to the link", async function (assert) {
    let actionCalled = false;
    const someAction = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>

            <a class="body-link" href="#somewhere">A link</a>
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{someAction}}
              @translatedLabel="Perform action"
            />
          </:footer>
        </DModal>
      </template>
    );

    await focus(".body-link");
    await triggerKeyEvent(".body-link", "keydown", "Enter");

    assert.false(
      actionCalled,
      "the link is what the user is standing on, so the modal is not submitted out from under it"
    );
  });

  test("enter with no primary button is left to the browser", async function (assert) {
    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <input class="body-input" type="text" />
          </:body>
          <:footer>
            <DButton class="btn-danger" @translatedLabel="Not primary" />
          </:footer>
        </DModal>
      </template>
    );

    let defaultPrevented = null;
    const bodyInput = find(".body-input");
    const observe = (event) => {
      defaultPrevented = event.defaultPrevented;
    };
    bodyInput.addEventListener("keydown", observe);
    try {
      await focus(".body-input");
      await triggerKeyEvent(".body-input", "keydown", "Enter");
    } finally {
      bodyInput.removeEventListener("keydown", observe);
    }

    assert.false(
      defaultPrevented,
      "with nothing to submit, the key is left alone rather than swallowed"
    );
  });

  test("enter does not fall through a disabled primary to the next one", async function (assert) {
    const calls = [];
    const onUpload = () => calls.push("upload");
    const onClose = () => calls.push("close");

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <input class="body-input" type="text" />
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{onUpload}}
              @disabled={{true}}
              @translatedLabel="Upload"
            />
            <DButton
              class="btn-primary"
              @action={{onClose}}
              @translatedLabel="Close"
            />
          </:footer>
        </DModal>
      </template>
    );

    await focus(".body-input");
    await triggerKeyEvent(".body-input", "keydown", "Enter");

    // The first primary is the modal's primary action whether or not it can act.
    // Skipping past it lands the press on a different button entirely, which in
    // a real footer is the one that closes the modal.
    assert.deepEqual(
      calls,
      [],
      "a disabled primary means nothing to submit, not submit the next thing along"
    );
  });

  test("enter is not claimed for a primary disabled by an ancestor fieldset", async function (assert) {
    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <input class="body-input" type="text" />
          </:body>
          <:footer>
            <fieldset disabled>
              <DButton class="btn-primary" @translatedLabel="Perform action" />
            </fieldset>
          </:footer>
        </DModal>
      </template>
    );

    let defaultPrevented = null;
    const bodyInput = find(".body-input");
    const observe = (event) => {
      defaultPrevented = event.defaultPrevented;
    };
    bodyInput.addEventListener("keydown", observe);
    try {
      await focus(".body-input");
      await triggerKeyEvent(".body-input", "keydown", "Enter");
    } finally {
      bodyInput.removeEventListener("keydown", observe);
    }

    // Asserted on the key rather than the action: the browser suppresses a click
    // on a fieldset-disabled control anyway, so whether the action ran says
    // nothing about whether the modal thought it had something to submit.
    // Claiming the key is the part that is actually the modal's doing.
    assert.false(
      defaultPrevented,
      "a control inside a disabled fieldset carries no attribute of its own, and is still nothing to submit"
    );
  });

  test("enter does not run a disabled primary rendered as a link", async function (assert) {
    let actionCalled = false;
    const someAction = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <input class="body-input" type="text" />
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{someAction}}
              @disabled={{true}}
              @href="/somewhere"
              @translatedLabel="Perform action"
            />
          </:footer>
        </DModal>
      </template>
    );

    await focus(".body-input");
    await triggerKeyEvent(".body-input", "keydown", "Enter");

    // An anchor is not a form control, so it never matches `:disabled` however
    // it was marked. The attribute is what is actually there.
    assert.false(
      actionCalled,
      "a primary marked unavailable is not clicked, whichever tag it renders as"
    );
  });

  test("enter on a focused select still submits the modal", async function (assert) {
    let actionCalled = false;
    const someAction = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>

            <select class="body-select">
              <option value="a">A</option>
            </select>
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{someAction}}
              @translatedLabel="Perform action"
            />
          </:footer>
        </DModal>
      </template>
    );

    await focus(".body-select");
    await triggerKeyEvent(".body-select", "keydown", "Enter");

    // A select does nothing with Enter of its own outside a form, so exempting
    // it would take the key from the modal and hand it to nothing.
    assert.true(
      actionCalled,
      "the modal keeps the key, because the select has no use for it"
    );
  });

  test("enter on a focused file input is left to the file input", async function (assert) {
    let actionCalled = false;
    const someAction = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <input class="body-file" type="file" />
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{someAction}}
              @translatedLabel="Upload"
            />
          </:footer>
        </DModal>
      </template>
    );

    await focus(".body-file");
    await triggerKeyEvent(".body-file", "keydown", "Enter");

    // Enter on a file input opens its picker, so the modal must not take the key
    // and submit instead.
    assert.false(
      actionCalled,
      "the file input keeps the key rather than the modal submitting under it"
    );
  });

  test("enter with a primary that cannot be clicked is left to the browser", async function (assert) {
    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <input class="body-input" type="text" />
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @disabled={{true}}
              @translatedLabel="Upload"
            />
          </:footer>
        </DModal>
      </template>
    );

    let defaultPrevented = null;
    const bodyInput = find(".body-input");
    const observe = (event) => {
      defaultPrevented = event.defaultPrevented;
    };
    bodyInput.addEventListener("keydown", observe);
    try {
      await focus(".body-input");
      await triggerKeyEvent(".body-input", "keydown", "Enter");
    } finally {
      bodyInput.removeEventListener("keydown", observe);
    }

    // Clicking a disabled primary does nothing, so claiming the key for it
    // spends the press on nothing at all.
    assert.false(
      defaultPrevented,
      "a primary that cannot act is not something to claim the key for"
    );
  });

  test("enter inside select-kit does not trigger default action", async function (assert) {
    let actionCalled = false;
    const someAction = () => {
      actionCalled = true;
    };

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <div class="select-kit">
              <input class="filter-input" type="text" />
            </div>
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{someAction}}
              @translatedLabel="Perform action"
            />
          </:footer>
        </DModal>
      </template>
    );

    await triggerKeyEvent(".filter-input", "keydown", "Enter");

    assert.false(
      actionCalled,
      "pressing enter inside select-kit does not trigger the default button"
    );
  });

  // VoiceOver announces a dialog with the number of boxes directly inside it ("dialog, with 3
  // items"). The outlets a modal provides for menus and announcements must not add to it.
  test("its dialog holds one box for assistive technology to count", async function (assert) {
    await render(
      <template>
        <A11yLiveRegions />
        <DModal @inline={{true}} @title="Manage">Body</DModal>
      </template>
    );

    const dialog = find("[aria-modal='true']");
    const boxed = [...dialog.children].filter(
      (child) => getComputedStyle(child).display !== "contents"
    );

    assert.deepEqual(
      boxed.map((child) => child.className),
      ["d-modal__container"],
      "only the container is a box inside the dialog"
    );
    assert
      .dom(".d-modal__container #a11y-announcements-polite")
      .exists("the polite live region is inside the container");
    assert
      .dom(".d-modal__container #a11y-announcements-assertive")
      .exists("the assertive live region is inside the container");
  });

  module("enter on a combobox", function (innerHooks) {
    innerHooks.beforeEach(function () {
      this.actionCalled = false;
      this.someAction = () => (this.actionCalled = true);
    });

    test("a closed select-only combobox keeps the key, since Enter opens it", async function (assert) {
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <div
                aria-expanded="false"
                class="body-combobox"
                role="combobox"
                tabindex="0"
              >Apple</div>
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );

      await focus(".body-combobox");
      await triggerKeyEvent(".body-combobox", "keydown", "Enter");

      assert.false(this.actionCalled, "the modal does not submit");
    });

    test("an open select-only combobox keeps the key, since Enter picks an option", async function (assert) {
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <div
                aria-expanded="true"
                class="body-combobox"
                role="combobox"
                tabindex="0"
              >Apple</div>
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );

      await focus(".body-combobox");
      await triggerKeyEvent(".body-combobox", "keydown", "Enter");

      assert.false(this.actionCalled, "the modal does not submit");
    });

    test("an open text-entry combobox keeps the key, since Enter picks an option", async function (assert) {
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <input
                aria-expanded="true"
                class="body-combobox"
                role="combobox"
                type="text"
              />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );

      await focus(".body-combobox");
      await triggerKeyEvent(".body-combobox", "keydown", "Enter");

      assert.false(this.actionCalled, "the modal does not submit");
    });

    test("a closed text-entry combobox still submits the modal, like any text field", async function (assert) {
      // ARIA 1.2 keeps `aria-controls` on a closed combobox, so its hidden listbox can stay mounted.
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <input
                aria-autocomplete="list"
                aria-controls="body-combobox-listbox"
                aria-expanded="false"
                class="body-combobox"
                role="combobox"
                type="text"
              />
              <ul hidden id="body-combobox-listbox" role="listbox">
                <li role="option">One</li>
              </ul>
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );

      await focus(".body-combobox");
      await triggerKeyEvent(".body-combobox", "keydown", "Enter");

      assert.true(this.actionCalled, "the modal submits");
    });
  });

  module("enter on a DSelect", function (innerHooks) {
    innerHooks.beforeEach(function () {
      this.actionCalled = false;
      this.selected = [];
      this.someAction = () => (this.actionCalled = true);
      this.onChange = (value) => this.selected.push(value);
    });

    test("an open typeahead selects the option instead of submitting the modal", async function (assert) {
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <DSelect @onChange={{this.onChange}} @options={{FRUITS}} />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );

      const select = dSelect();
      await select.search("app");
      await select.press("Enter");

      assert.deepEqual(
        this.selected,
        [1],
        "Enter picks the highlighted option"
      );
      assert.false(this.actionCalled, "the modal does not submit as well");
    });

    test("Enter on a focused option picks it instead of submitting the modal", async function (assert) {
      // The narrow layout opens a static select's list in a sheet and moves focus onto the options.
      forceMobile();
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <DSelect
                @onChange={{this.onChange}}
                @options={{FRUITS}}
                @variant="static"
              />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );
      await dSelect().open();
      await triggerKeyEvent(document.activeElement, "keydown", "ArrowDown");
      assert.dom(document.activeElement).hasAttribute("role", "option");

      await triggerKeyEvent(document.activeElement, "keydown", "Enter");

      assert.deepEqual(this.selected, [2], "Enter picks the focused option");
      assert.false(this.actionCalled, "the modal does not submit as well");
    });

    test("a closed typeahead still submits the modal", async function (assert) {
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <DSelect @onChange={{this.onChange}} @options={{FRUITS}} />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );

      const select = dSelect();
      await select.focus();
      await select.press("Enter");

      // A closed typeahead is a text field with no use for Enter, so the modal keeps
      // the key, as it does for any text field.
      assert.true(this.actionCalled, "the modal submits");
      assert.deepEqual(this.selected, [], "nothing is selected");
    });

    test("a closed static select opens instead of submitting the modal", async function (assert) {
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <DSelect
                @onChange={{this.onChange}}
                @options={{FRUITS}}
                @variant="static"
              />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );

      const select = dSelect();
      await select.focus();
      await select.press("Enter");

      assert.dSelect(select).isOpen("Enter opens the list");
      assert.false(this.actionCalled, "the modal does not submit");
    });

    test("an open static select selects the active option instead of submitting the modal", async function (assert) {
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <DSelect
                @onChange={{this.onChange}}
                @options={{FRUITS}}
                @variant="static"
              />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );

      const select = dSelect();
      await select.focus();
      await select.press("ArrowDown");
      await select.press("Enter");

      assert.deepEqual(this.selected, [1], "Enter picks the active option");
      assert.false(this.actionCalled, "the modal does not submit as well");
    });

    test("the button variant's filter selects the option instead of submitting the modal", async function (assert) {
      await render(
        <template>
          <DModal @inline={{true}}>
            <:body>
              <DSelect
                @onChange={{this.onChange}}
                @options={{FRUITS}}
                @variant="button"
              />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.someAction}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );

      const select = dSelect();
      await select.search("app");
      await select.press("ArrowDown");
      await select.press("Enter");

      assert.deepEqual(this.selected, [1], "Enter picks the option");
      assert.false(this.actionCalled, "the modal does not submit as well");
    });
  });

  test("enter on a focused listbox option is left to the listbox", async function (assert) {
    let actionCalled = false;
    const someAction = () => (actionCalled = true);

    await render(
      <template>
        <DModal @inline={{true}}>
          <:body>
            <ul aria-label="Fruit" role="listbox">
              <li aria-selected="false" role="option" tabindex="0">Apple</li>
              <li
                aria-selected="false"
                class="body-option"
                role="option"
                tabindex="-1"
              >Banana</li>
            </ul>
          </:body>
          <:footer>
            <DButton
              class="btn-primary"
              @action={{someAction}}
              @translatedLabel="Perform action"
            />
          </:footer>
        </DModal>
      </template>
    );

    await focus(".body-option");
    await triggerKeyEvent(".body-option", "keydown", "Enter");

    assert.false(actionCalled, "the modal does not submit");
  });

  module("Escape in the modal's own list search", function (innerHooks) {
    innerHooks.beforeEach(function () {
      this.closed = 0;
      this.closeModal = () => this.closed++;
    });

    test("a search field driving a listbox keeps the modal open while it holds text", async function (assert) {
      await render(
        <template>
          <DModal @closeModal={{this.closeModal}} @inline={{true}}>
            <:body>
              <input
                aria-autocomplete="list"
                aria-controls="own-options"
                class="own-search"
                type="search"
              />
              <ul id="own-options" role="listbox"></ul>
            </:body>
          </DModal>
        </template>
      );

      await fillIn(".own-search", "app");
      await triggerKeyEvent(".own-search", "keydown", "Escape");
      assert.strictEqual(this.closed, 0, "the field's list keeps the key");

      await fillIn(".own-search", "");
      await triggerKeyEvent(".own-search", "keydown", "Escape");
      assert.strictEqual(this.closed, 1, "an empty field closes the modal");
    });

    test("a plain search field with text does not hold Escape", async function (assert) {
      await render(
        <template>
          <DModal @closeModal={{this.closeModal}} @inline={{true}}>
            <:body><input class="plain-search" type="search" /></:body>
          </DModal>
        </template>
      );

      await fillIn(".plain-search", "app");
      await triggerKeyEvent(".plain-search", "keydown", "Escape");

      assert.strictEqual(
        this.closed,
        1,
        "browsers differ on clearing it, so the modal closes as before"
      );
    });

    test("a plain text field with text does not hold Escape, with or without `aria-autocomplete`", async function (assert) {
      await render(
        <template>
          <DModal @closeModal={{this.closeModal}} @inline={{true}}>
            <:body>
              <input class="plain" type="text" />
              <input aria-autocomplete="list" class="plain-ac" type="text" />
            </:body>
          </DModal>
        </template>
      );

      await fillIn(".plain", "draft");
      await triggerKeyEvent(".plain", "keydown", "Escape");
      assert.strictEqual(this.closed, 1, "a plain field");

      await fillIn(".plain-ac", "draft");
      await triggerKeyEvent(".plain-ac", "keydown", "Escape");
      assert.strictEqual(this.closed, 2, "a field with `aria-autocomplete`");
    });

    test("Escape during IME composition does not close the modal", async function (assert) {
      await render(
        <template>
          <DModal @closeModal={{this.closeModal}} @inline={{true}}>
            <:body><input class="ime-input" type="text" /></:body>
          </DModal>
        </template>
      );

      await focus(".ime-input");
      const inputElement = find(".ime-input");

      inputElement.dispatchEvent(
        new KeyboardEvent("keydown", {
          key: "Escape",
          isComposing: true,
          bubbles: true,
        })
      );
      inputElement.dispatchEvent(
        new KeyboardEvent("keydown", {
          key: "Escape",
          keyCode: 229,
          bubbles: true,
        })
      );
      await settled();

      assert.strictEqual(
        this.closed,
        0,
        "ignores Escape while an IME composition is active"
      );

      await triggerKeyEvent(".ime-input", "keydown", "Escape");
      assert.strictEqual(
        this.closed,
        1,
        "closes the modal on non-composing Escape"
      );
    });
  });

  module("escape in a DSelectList", function (innerHooks) {
    innerHooks.beforeEach(function () {
      this.closed = 0;
      this.closeModal = () => this.closed++;
      this.onChange = () => {};
    });

    test("an empty search with nothing listed still keeps Enter from the modal", async function (assert) {
      let submitted = false;
      const submit = () => (submitted = true);
      const load = () => FRUITS;
      await render(
        <template>
          <DModal @closeModal={{this.closeModal}} @inline={{true}}>
            <:body>
              <DSelectList
                @load={{load}}
                @minChars={{3}}
                @onChange={{this.onChange}}
              />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{submit}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );
      const list = dSelect(".d-select.--list");

      await list.focus();
      await list.press("Enter");

      assert.false(submitted, "Enter does not submit the modal");
    });

    test("a query, even one matching nothing, keeps Enter and Escape from the modal", async function (assert) {
      let submitted = false;
      const submit = () => (submitted = true);
      await render(
        <template>
          <DModal @closeModal={{this.closeModal}} @inline={{true}}>
            <:body>
              <DSelectList @onChange={{this.onChange}} @options={{FRUITS}} />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{submit}}
                @translatedLabel="Perform action"
              />
            </:footer>
          </DModal>
        </template>
      );
      const list = dSelect(".d-select.--list");

      await list.search("zzz");
      await list.press("Enter");
      assert.false(submitted, "Enter with no results does not submit");

      await list.press("Escape");
      assert
        .dom(list.searchField())
        .hasValue("", "Escape clears a query with no results");
      assert.strictEqual(this.closed, 0, "and the modal stays open");

      await list.search("app");
      await list.press("Escape");

      assert.dom(list.searchField()).hasValue("", "the query is cleared");
      assert.strictEqual(this.closed, 0, "the modal stays open");

      await list.press("Escape");

      assert.strictEqual(
        this.closed,
        1,
        "an empty query leaves Escape to the modal"
      );
    });

    test("a list that is the modal's first field takes focus as the modal opens", async function (assert) {
      await render(
        <template>
          <DModal @closeModal={{this.closeModal}} @inline={{true}}>
            <:body>
              <DSelectList @onChange={{this.onChange}} @options={{FRUITS}} />
            </:body>
          </DModal>
        </template>
      );

      assert
        .dom(dSelect(".d-select.--list").searchField())
        .isFocused("the search field holds focus");
    });
  });

  for (const [name, phone, variant] of [
    ["static select", false, "static"],
    ["phone select", true, undefined],
  ]) {
    test(`a ${name} that is the modal's first field takes focus as the modal opens`, async function (assert) {
      if (phone) {
        forceMobile();
      }
      const onChange = () => {};

      await render(
        <template>
          <DModal @inline={{true}} @title="Assign">
            <:body>
              <DSelect
                @clearMode="never"
                @onChange={{onChange}}
                @options={{FRUITS}}
                @value={{1}}
                @variant={{variant}}
              />
              <input type="text" />
            </:body>
          </DModal>
        </template>
      );

      assert.dom(".d-select").isFocused();
    });
  }

  for (const [name, Field, held] of [
    ["text area", DTextarea, undefined],
    ["text field", DTextField, undefined],
    ["text area holding a number", DTextarea, 5],
    ["text field holding a number", DTextField, 5],
  ]) {
    test(`a phone select opens from an untouched ${name}`, async function (assert) {
      forceMobile();
      const note = tracked(held);
      const onChange = () => {};

      await render(
        <template>
          <DModal @inline={{true}} @title="Assign">
            <:body>
              <Field class="note" @value={{note.value}} />
              <DSelect @onChange={{onChange}} @options={{FRUITS}} />
            </:body>
          </DModal>
        </template>
      );
      await focus(".note");
      const select = dSelect(".d-select");
      await select.open();

      assert.strictEqual(select.options().length, 2);
      assert.strictEqual(note.value, held, "leaving it writes nothing");
    });
  }

  test("does not swallow keystrokes aimed at a modal stacked above it", async function (assert) {
    await render(
      <template>
        <DModal @inline={{true}} @title="Underlying modal" />
        <DModal @inline={{true}} @title="Stacked modal">
          <:body>
            <input class="stacked-modal-input" type="text" />
          </:body>
        </DModal>
      </template>
    );

    const inputElement = document.querySelector(".stacked-modal-input");
    inputElement.focus();

    const event = new KeyboardEvent("keydown", {
      key: "a",
      bubbles: true,
      cancelable: true,
    });
    inputElement.dispatchEvent(event);

    assert.false(
      event.defaultPrevented,
      "the underlying modal does not preventDefault keystrokes aimed at the modal stacked above it"
    );
  });

  module("Escape with stacked layers", function (innerHooks) {
    innerHooks.beforeEach(function () {
      this.upperOpen = tracked(false);
      this.closed = { lower: 0, upper: 0 };
      this.closeLower = () => this.closed.lower++;
      this.closeUpper = () => {
        this.closed.upper++;
        this.upperOpen.value = false;
      };
    });

    for (const [where, focusUpper] of [
      ["focus in it", true],
      ["focus on the page", false],
    ]) {
      test(`Escape closes only the modal opened last, ${where}`, async function (assert) {
        await render(
          <template>
            <DModal
              class="lower-modal"
              @closeModal={{this.closeLower}}
              @inline={{true}}
            />
            {{#if this.upperOpen.value}}
              <DModal
                class="upper-modal"
                @closeModal={{this.closeUpper}}
                @inline={{true}}
              >
                <:body><input class="upper-input" type="text" /></:body>
              </DModal>
            {{/if}}
          </template>
        );
        this.upperOpen.value = true;
        await settled();

        if (focusUpper) {
          await focus(".upper-input");
        } else {
          document.activeElement.blur();
        }
        await triggerKeyEvent(document.activeElement, "keydown", "Escape");

        assert.strictEqual(this.closed.upper, 1, "the upper modal closes");
        assert.strictEqual(this.closed.lower, 0, "the lower modal stays open");

        await triggerKeyEvent(document.activeElement, "keydown", "Escape");

        assert.strictEqual(
          this.closed.lower,
          1,
          "the next Escape closes the lower modal"
        );
      });
    }

    test("Escape on a top modal that can't be dismissed leaves the one below open", async function (assert) {
      await render(
        <template>
          <DModal
            class="lower-modal"
            @closeModal={{this.closeLower}}
            @inline={{true}}
          />
          {{#if this.upperOpen.value}}
            <DModal
              class="upper-modal"
              @closeModal={{this.closeUpper}}
              @dismissable={{false}}
              @inline={{true}}
            >
              <:body><input class="upper-input" type="text" /></:body>
            </DModal>
          {{/if}}
        </template>
      );
      this.upperOpen.value = true;
      await settled();
      await focus(".upper-input");
      await triggerKeyEvent(".upper-input", "keydown", "Escape");

      assert.strictEqual(this.closed.upper, 0, "the upper modal stays open");
      assert.strictEqual(this.closed.lower, 0, "the lower modal stays open");
    });

    test("Escape on a top modal that vetoes closing leaves the one below open", async function (assert) {
      const veto = async () => false;

      await render(
        <template>
          <DModal
            class="lower-modal"
            @closeModal={{this.closeLower}}
            @inline={{true}}
          />
          {{#if this.upperOpen.value}}
            <DModal
              class="upper-modal"
              @beforeClose={{veto}}
              @closeModal={{this.closeUpper}}
              @inline={{true}}
            >
              <:body><input class="upper-input" type="text" /></:body>
            </DModal>
          {{/if}}
        </template>
      );
      this.upperOpen.value = true;
      await settled();
      await focus(".upper-input");
      await triggerKeyEvent(".upper-input", "keydown", "Escape");

      assert.strictEqual(this.closed.upper, 0, "the upper modal stays open");
      assert.strictEqual(this.closed.lower, 0, "the lower modal stays open");
    });

    test("Escape closes a modal nested in another before its parent", async function (assert) {
      await render(
        <template>
          <DModal
            class="lower-modal"
            @closeModal={{this.closeLower}}
            @inline={{true}}
          >
            <:body>
              <DModal
                class="upper-modal"
                @closeModal={{this.closeUpper}}
                @inline={{true}}
              >
                <:body><input class="upper-input" type="text" /></:body>
              </DModal>
            </:body>
          </DModal>
        </template>
      );
      await focus(".upper-input");
      await triggerKeyEvent(".upper-input", "keydown", "Escape");

      assert.strictEqual(this.closed.upper, 1, "the nested modal closes");
      assert.strictEqual(this.closed.lower, 0, "its parent stays open");
    });

    test("Escape closes a modal opened over a menu that is still open, and leaves the menu", async function (assert) {
      await render(
        <template>
          <DMenu
            @contentClass="under-menu"
            @inline={{true}}
            @label="Options"
            @triggerClass="under-menu-trigger"
          />
          {{#if this.upperOpen.value}}
            <DModal
              class="upper-modal"
              @closeModal={{this.closeUpper}}
              @inline={{true}}
            >
              <:body><input class="upper-input" type="text" /></:body>
            </DModal>
          {{/if}}
        </template>
      );
      await click(".under-menu-trigger");
      this.upperOpen.value = true;
      await settled();
      await focus(".upper-input");

      assert
        .dom(".under-menu")
        .exists("the menu is still open under the modal");

      await triggerKeyEvent(".upper-input", "keydown", "Escape");

      assert.strictEqual(this.closed.upper, 1, "the modal closes");
      assert.dom(".under-menu").exists("the menu under it stays open");
    });

    test("Escape closes a modal rendered inside an element that closes on Escape", async function (assert) {
      let closedFloat = 0;
      const closeFloat = () => closedFloat++;

      await render(
        <template>
          <div {{FloatKitCloseOnEscape closeFloat}}>
            <DModal @closeModal={{this.closeUpper}} @inline={{true}} />
          </div>
        </template>
      );
      await triggerKeyEvent(document.body, "keydown", "Escape");

      assert.strictEqual(this.closed.upper, 1, "the modal inside closes");
      assert.strictEqual(closedFloat, 0, "the element around it stays open");
    });

    test("Escape closes a modal under a tooltip that doesn't close on Escape", async function (assert) {
      await render(
        <template>
          <DModal @closeModal={{this.closeLower}} @inline={{true}}>
            <DTooltip
              @closeOnEscape={{false}}
              @content="Tip"
              @inline={{true}}
              @label="Help"
            />
          </DModal>
        </template>
      );
      await triggerEvent(".fk-d-tooltip__trigger", "pointermove");

      assert.dom(".fk-d-tooltip__content").exists("the tooltip is open");

      await triggerKeyEvent(document.activeElement, "keydown", "Escape");

      assert.strictEqual(this.closed.lower, 1, "the modal closes");
      assert.dom(".fk-d-tooltip__content").exists("the tooltip stays open");
    });

    test("Escape skips a hidden modal until it is shown again", async function (assert) {
      const hidden = tracked(true);

      await render(
        <template>
          <DModal @closeModal={{this.closeLower}} @inline={{true}} />
          <DModal
            @closeModal={{this.closeUpper}}
            @hidden={{hidden.value}}
            @inline={{true}}
          />
        </template>
      );
      await triggerKeyEvent(document.body, "keydown", "Escape");

      assert.strictEqual(this.closed.lower, 1, "the visible modal closes");
      assert.strictEqual(this.closed.upper, 0, "the hidden modal ignores it");

      hidden.value = false;
      await settled();
      await triggerKeyEvent(document.body, "keydown", "Escape");

      assert.strictEqual(this.closed.upper, 1, "the shown modal closes");
      assert.strictEqual(this.closed.lower, 1, "the one below stays open");
    });

    test("Escape closes a top modal while a list search below it holds text", async function (assert) {
      await render(
        <template>
          <DModal @closeModal={{this.closeLower}} @inline={{true}}>
            <:body>
              <input
                aria-autocomplete="list"
                aria-controls="lower-options"
                class="lower-search"
                type="search"
              />
              <ul id="lower-options" role="listbox"></ul>
            </:body>
          </DModal>
          {{#if this.upperOpen.value}}
            <DModal
              @autofocus={{false}}
              @closeModal={{this.closeUpper}}
              @inline={{true}}
            />
          {{/if}}
        </template>
      );
      await fillIn(".lower-search", "app");
      this.upperOpen.value = true;
      await settled();

      assert.dom(".lower-search").isFocused("focus stays in the field below");

      await triggerKeyEvent(".lower-search", "keydown", "Escape");

      assert.strictEqual(this.closed.upper, 1, "the top modal closes");
      assert.strictEqual(this.closed.lower, 0, "the modal below stays open");
    });
  });

  module("Enter with stacked layers", function (innerHooks) {
    innerHooks.beforeEach(function () {
      this.upperOpen = tracked(false);
      this.submitted = { lower: 0, upper: 0 };
      this.submitLower = () => this.submitted.lower++;
      this.submitUpper = () => this.submitted.upper++;
    });

    test("Enter on a modal opened over another acts only for the upper one", async function (assert) {
      await render(
        <template>
          <DModal class="lower-modal" @inline={{true}}>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.submitLower}}
                @translatedLabel="Lower action"
              />
            </:footer>
          </DModal>
          {{#if this.upperOpen.value}}
            <DModal class="upper-modal" @inline={{true}}>
              <:footer>
                <DButton
                  class="btn-primary"
                  @action={{this.submitUpper}}
                  @translatedLabel="Upper action"
                />
              </:footer>
            </DModal>
          {{/if}}
        </template>
      );
      this.upperOpen.value = true;
      await settled();

      await focus(".upper-modal .d-modal__body");
      await triggerKeyEvent(".upper-modal .d-modal__body", "keydown", "Enter");

      assert.strictEqual(this.submitted.upper, 1, "the upper modal submits");
      assert.strictEqual(
        this.submitted.lower,
        0,
        "the lower modal does not submit"
      );
    });

    test("Enter on a modal without a primary action leaves the modal below it alone", async function (assert) {
      await render(
        <template>
          <DModal class="lower-modal" @inline={{true}}>
            <:body>
              <input class="lower-input" type="text" />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.submitLower}}
                @translatedLabel="Lower action"
              />
            </:footer>
          </DModal>
          {{#if this.upperOpen.value}}
            <DModal class="upper-modal" @inline={{true}} />
          {{/if}}
        </template>
      );
      this.upperOpen.value = true;
      await settled();

      await focus(".upper-modal .d-modal__body");
      await triggerKeyEvent(".upper-modal .d-modal__body", "keydown", "Enter");

      assert.strictEqual(
        this.submitted.lower,
        0,
        "the lower modal does not submit while the upper one is open"
      );

      this.upperOpen.value = false;
      await settled();
      await focus(".lower-input");
      await triggerKeyEvent(".lower-input", "keydown", "Enter");

      assert.strictEqual(
        this.submitted.lower,
        1,
        "the lower modal submits again once the upper one closes"
      );
    });

    test("Enter on a modal nested in another acts only for the nested one", async function (assert) {
      await render(
        <template>
          <DModal class="lower-modal" @inline={{true}}>
            <:body>
              <DModal class="upper-modal" @inline={{true}}>
                <:footer>
                  <DButton
                    class="btn-primary"
                    @action={{this.submitUpper}}
                    @translatedLabel="Upper action"
                  />
                </:footer>
              </DModal>
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.submitLower}}
                @translatedLabel="Lower action"
              />
            </:footer>
          </DModal>
        </template>
      );

      await focus(".upper-modal .d-modal__body");
      await triggerKeyEvent(".upper-modal .d-modal__body", "keydown", "Enter");

      assert.strictEqual(this.submitted.upper, 1, "the nested modal submits");
      assert.strictEqual(this.submitted.lower, 0, "its parent does not");
    });

    test("Enter still submits a modal under an open tooltip", async function (assert) {
      await render(
        <template>
          <DModal class="lower-modal" @inline={{true}}>
            <:body>
              <input class="lower-input" type="text" />
              <DTooltip @content="Tip" @inline={{true}} @label="Help" />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.submitLower}}
                @translatedLabel="Lower action"
              />
            </:footer>
          </DModal>
        </template>
      );
      await triggerEvent(".fk-d-tooltip__trigger", "pointermove");
      await focus(".lower-input");

      assert.dom(".fk-d-tooltip__content").exists("the tooltip is open");

      await triggerKeyEvent(".lower-input", "keydown", "Enter");

      assert.strictEqual(this.submitted.lower, 1, "the modal submits");
    });

    test("Enter still submits a modal under an open popup menu", async function (assert) {
      await render(
        <template>
          <DModal class="lower-modal" @inline={{true}}>
            <:body>
              <input class="lower-input" type="text" />
              <DMenu
                @content="Menu content"
                @contentClass="popup-menu"
                @inline={{true}}
                @label="Options"
                @triggerClass="popup-menu-trigger"
              />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.submitLower}}
                @translatedLabel="Lower action"
              />
            </:footer>
          </DModal>
        </template>
      );
      await click(".popup-menu-trigger");
      await focus(".lower-input");

      assert.dom(".popup-menu").exists("the menu is open");

      await triggerKeyEvent(".lower-input", "keydown", "Enter");

      assert.strictEqual(this.submitted.lower, 1, "the modal submits");
    });

    test("Enter in a menu sheet opened over a modal leaves the modal alone", async function (assert) {
      forceMobile();

      await render(
        <template>
          <DModal class="lower-modal" @inline={{true}}>
            <:body>
              <DMenu
                @content="Menu content"
                @identifier="over-modal"
                @inline={{true}}
                @label="Options"
                @modalForMobile={{true}}
                @triggerClass="over-modal-trigger"
              />
            </:body>
            <:footer>
              <DButton
                class="btn-primary"
                @action={{this.submitLower}}
                @translatedLabel="Lower action"
              />
            </:footer>
          </DModal>
        </template>
      );
      await click(".over-modal-trigger");

      assert.dom(".fk-d-menu-modal").exists("the menu opens as a sheet");

      await focus(".fk-d-menu-modal .d-modal__body");
      await triggerKeyEvent(
        ".fk-d-menu-modal .d-modal__body",
        "keydown",
        "Enter"
      );

      assert.strictEqual(
        this.submitted.lower,
        0,
        "the modal under the sheet does not submit"
      );
    });
  });

  test("a modal opened over others covers them with its backdrop", async function (assert) {
    const modal = this.owner.lookup("service:modal");
    const second = tracked(false);
    const third = tracked(false);
    // Names what a tap at the top of `selector` lands on: a modal, or the backdrop rendered
    // after one.
    const layerAt = (selector) => {
      const { left, top, width } = find(selector).getBoundingClientRect();
      const hit = document.elementFromPoint(left + width / 2, top + 4);
      const isBackdrop = hit?.classList.contains("d-modal__backdrop");
      const owner = isBackdrop
        ? hit.previousElementSibling
        : hit?.closest(".d-modal");
      const name = ["first", "second", "third"].find((n) =>
        owner?.classList.contains(`${n}-modal`)
      );
      return isBackdrop ? `${name} backdrop` : name;
    };

    await render(
      <template>
        <div {{didInsert modal.setContainerElement}}></div>
        <DModal class="first-modal" @closeModal={{noop}} @title="First">
          <:body><div style="height: 240px"></div></:body>
        </DModal>
        {{#if second.value}}
          <DModal class="second-modal" @closeModal={{noop}} @title="Second">
            <:body><div style="height: 120px"></div></:body>
          </DModal>
        {{/if}}
        {{#if third.value}}
          <DModal class="third-modal" @closeModal={{noop}} @title="Third" />
        {{/if}}
      </template>
    );

    second.value = true;
    await settled();

    assert.strictEqual(
      layerAt(".first-modal .d-modal__header"),
      "second backdrop",
      "a tap on the first modal lands on the second one's backdrop"
    );
    assert.strictEqual(
      layerAt(".second-modal .d-modal__header"),
      "second",
      "the second modal takes its own taps"
    );

    third.value = true;
    await settled();

    assert.strictEqual(
      layerAt(".first-modal .d-modal__header"),
      "third backdrop",
      "a tap on the first modal lands on the third one's backdrop"
    );
    assert.strictEqual(
      layerAt(".second-modal .d-modal__header"),
      "third backdrop",
      "so does a tap on the second modal"
    );
    assert.strictEqual(
      layerAt(".third-modal .d-modal__header"),
      "third",
      "the third modal takes its own taps"
    );
  });
});
