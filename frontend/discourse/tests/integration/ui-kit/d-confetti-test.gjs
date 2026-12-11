import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import DConfetti from "discourse/ui-kit/d-confetti";

module("Integration | ui-kit | DConfetti", function (hooks) {
  setupRenderingTest(hooks);

  function stubReducedMotion(matches) {
    const matchMedia = window.matchMedia;
    sinon
      .stub(window, "matchMedia")
      .callsFake((query) =>
        query === "(prefers-reduced-motion: reduce)"
          ? { matches }
          : matchMedia.call(window, query)
      );
  }

  test("renders a decorative burst of particles", async function (assert) {
    stubReducedMotion(false);

    await render(<template><DConfetti /></template>);

    assert
      .dom(".d-confetti")
      .hasAttribute("aria-hidden", "true", "hidden from assistive technology");
    assert
      .dom(".d-confetti .d-confetti__particle")
      .exists({ count: 50 }, "one element per particle");
  });

  test("forwards attributes to its element", async function (assert) {
    stubReducedMotion(false);

    await render(
      <template><DConfetti class="celebration" data-burst="first" /></template>
    );

    assert
      .dom(".d-confetti.celebration")
      .hasAttribute("data-burst", "first", "attributes land on the burst");
  });

  test("renders nothing when the user prefers reduced motion", async function (assert) {
    stubReducedMotion(true);

    await render(<template><DConfetti /></template>);

    assert.dom(".d-confetti").doesNotExist();
  });
});
