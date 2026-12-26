import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import { render, triggerEvent } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DToast from "discourse/float-kit/components/d-toast";
import DToastInstance from "discourse/float-kit/lib/d-toast-instance";
import { withSilencedDeprecationsAsync } from "discourse/lib/deprecated";
import { forceMobile } from "discourse/lib/mobile";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

function createCustomToastInstance(owner, options, newClose) {
  class CustomToastInstance extends DToastInstance {
    constructor() {
      super(owner, options);
    }

    @action
    close() {
      newClose.apply(this);
    }
  }

  return new CustomToastInstance(owner, options);
}

module("Integration | Component | FloatKit | DToast", function (hooks) {
  setupRenderingTest(hooks);

  test("swipe up to close", async function (assert) {
    let closing = false;
    forceMobile();
    const toast = createCustomToastInstance(getOwner(this), {}, () => {
      closing = true;
    });

    await render(<template><DToast @toast={{toast}} /></template>);

    assert.dom(".fk-d-toast").exists();

    const realNow = Date.now.bind(Date);
    let offsetMs = 0;
    const clock = sinon.stub(Date, "now").callsFake(() => realNow() + offsetMs);
    try {
      await triggerEvent(".fk-d-toast", "touchstart", {
        touches: [{ clientX: 0, clientY: 0 }],
        changedTouches: [{ clientX: 0, clientY: 0 }],
      });

      offsetMs += 16;
      await triggerEvent(".fk-d-toast", "touchmove", {
        touches: [{ clientX: 0, clientY: -100 }],
        changedTouches: [{ clientX: 0, clientY: -100 }],
      });

      offsetMs += 16;
      await triggerEvent(".fk-d-toast", "touchend", {
        touches: [{ clientX: 0, clientY: -100 }],
        changedTouches: [{ clientX: 0, clientY: -100 }],
      });
    } finally {
      clock.restore();
    }

    assert.true(closing);
  });

  test("duration", async function (assert) {
    let toast = new DToastInstance(getOwner(this), {
      duration: 9999,
      data: { message: "test" },
    });
    await withSilencedDeprecationsAsync(
      "float-kit.d-toast.duration",
      async () => await render(<template><DToast @toast={{toast}} /></template>)
    );

    assert
      .dom(".fk-d-toast")
      .hasAttribute(
        "data-test-duration",
        "9999",
        "it accepts an arbitrary duration for backwards compatibility"
      );

    toast = new DToastInstance(getOwner(this), {
      duration: "short",
      data: { message: "test" },
    });
    await render(<template><DToast @toast={{toast}} /></template>);

    assert
      .dom(".fk-d-toast")
      .hasAttribute(
        "data-test-duration",
        "3000",
        "it `converts `short` to 3000ms"
      );

    toast = new DToastInstance(getOwner(this), {
      duration: "long",
      data: { message: "test" },
    });
    await render(<template><DToast @toast={{toast}} /></template>);

    assert
      .dom(".fk-d-toast")
      .hasAttribute(
        "data-test-duration",
        "5000",
        "it `converts `long` to 5000ms"
      );

    toast = new DToastInstance(getOwner(this), {
      duration: "extra-long",
      data: { message: "test" },
    });
    await render(<template><DToast @toast={{toast}} /></template>);

    assert
      .dom(".fk-d-toast")
      .hasAttribute(
        "data-test-duration",
        "15000",
        "it converts `extra-long` to 15000ms"
      );
  });
});
