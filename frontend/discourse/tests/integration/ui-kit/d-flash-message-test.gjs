import { tracked } from "@glimmer/tracking";
import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DFlashMessage from "discourse/ui-kit/d-flash-message";

function announcements(owner) {
  return owner
    .lookup("service:a11y")
    .announcementHistory.map(({ text, type }) => ({ text, type }));
}

module("Integration | ui-kit | DFlashMessage", function (hooks) {
  setupRenderingTest(hooks);

  test("it renders the correct class for a success flash", async function (assert) {
    const flash = "Success message";
    const type = "success";

    await render(
      <template><DFlashMessage @flash={{flash}} @type={{type}} /></template>
    );

    assert.dom(".alert.alert-success").hasText(flash);
    assert.dom(".alert").hasClass("alert-success");
  });

  test("it renders the correct class for an error flash", async function (assert) {
    const flash = "Error message";
    const type = "error";

    await render(
      <template><DFlashMessage @flash={{flash}} @type={{type}} /></template>
    );

    assert.dom(".alert.alert-error").hasText(flash);
    assert.dom(".alert").hasClass("alert-error");
  });

  test("it renders the correct class for a warning flash", async function (assert) {
    const flash = "Warning message";
    const type = "warning";

    await render(
      <template><DFlashMessage @flash={{flash}} @type={{type}} /></template>
    );

    assert.dom(".alert.alert-warning").hasText(flash);
    assert.dom(".alert").hasClass("alert-warning");
  });

  test("it renders the correct class for an info flash", async function (assert) {
    const flash = "Info message";
    const type = "info";

    await render(
      <template><DFlashMessage @flash={{flash}} @type={{type}} /></template>
    );

    assert.dom(".alert.alert-info").hasText(flash);
    assert.dom(".alert").hasClass("alert-info");
  });

  test("it does not announce by default", async function (assert) {
    await render(
      <template>
        <DFlashMessage @flash="Static banner" @type="error" />
      </template>
    );

    assert.deepEqual(
      announcements(this.owner),
      [],
      "stays silent unless @announce is enabled"
    );
    assert
      .dom(".alert")
      .doesNotHaveAttribute("role", "does not add an implicit role");
  });

  test("with @announce={{true}}, error and untyped messages are announced assertively", async function (assert) {
    await render(
      <template>
        <DFlashMessage
          @announce={{true}}
          @flash="Error message"
          @type="error"
        />
      </template>
    );

    assert
      .dom(".alert")
      .doesNotHaveAttribute("role", "announces through the a11y service only");

    await render(
      <template>
        <DFlashMessage @announce={{true}} @flash="Untyped error" />
      </template>
    );

    assert.deepEqual(
      announcements(this.owner),
      [
        { text: "Error message", type: "assertive" },
        { text: "Untyped error", type: "assertive" },
      ],
      "announces error and untyped messages assertively"
    );
  });

  test("with @announce={{true}}, success, warning and info messages are announced politely", async function (assert) {
    for (const type of ["success", "warning", "info"]) {
      await render(
        <template>
          <DFlashMessage
            @announce={{true}}
            @flash="Message for {{type}}"
            @type={{type}}
          />
        </template>
      );
    }

    assert.deepEqual(
      announcements(this.owner),
      [
        { text: "Message for success", type: "polite" },
        { text: "Message for warning", type: "polite" },
        { text: "Message for info", type: "polite" },
      ],
      "announces non-error severities politely"
    );
  });

  test("@announce accepts an explicit priority or false", async function (assert) {
    await render(
      <template>
        <DFlashMessage
          @announce="assertive"
          @flash="Urgent warning"
          @type="warning"
        />
        <DFlashMessage
          @announce="polite"
          @flash="Low-priority error"
          @type="error"
        />
        <DFlashMessage
          @announce={{false}}
          @flash="Silent error"
          @type="error"
        />
      </template>
    );

    assert.deepEqual(
      announcements(this.owner),
      [
        { text: "Urgent warning", type: "assertive" },
        { text: "Low-priority error", type: "polite" },
      ],
      "honors explicit assertive, polite, and false overrides"
    );
  });

  test("re-announces when the message changes or @announceKey increments", async function (assert) {
    const flash = tracked("First error");
    const announceKey = tracked(1);

    await render(
      <template>
        <DFlashMessage
          @announce={{true}}
          @announceKey={{announceKey.value}}
          @flash={{flash.value}}
          @type="error"
        />
      </template>
    );

    flash.value = "Second error";
    await settled();

    announceKey.value = 2;
    await settled();

    assert.deepEqual(
      announcements(this.owner),
      [
        { text: "First error", type: "assertive" },
        { text: "Second error", type: "assertive" },
        { text: "Second error", type: "assertive" },
      ],
      "announces text updates and explicit key-driven repeats"
    );
  });

  test("it does not render anything when flash is not provided", async function (assert) {
    await render(<template><DFlashMessage @announce={{true}} /></template>);

    assert.dom(".alert").doesNotExist();
    assert.deepEqual(
      announcements(this.owner),
      [],
      "does not announce when nothing is rendered"
    );
  });
});
