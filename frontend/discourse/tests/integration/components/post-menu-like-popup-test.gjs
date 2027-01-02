import { find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import LikeButton from "discourse/components/post/menu/buttons/like";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | post menu like popup", function (hooks) {
  setupRenderingTest(hooks, { anonymous: true });

  hooks.afterEach(() => sinon.restore());

  test("eligible anonymous likes reach the deferred action in the click stack", async function (assert) {
    const popup = this.owner.lookup("service:discourse-connect-login-popup");
    sinon.stub(popup, "isEligible").get(() => true);
    const actions = { toggleLike: sinon.stub() };
    const post = { showLike: true, topic: {} };
    await render(
      <template>
        <LikeButton @buttonActions={{actions}} @post={{post}} />
      </template>
    );

    find(".toggle-like").click();

    assert.true(
      actions.toggleLike.calledOnce,
      "does not wait for the animation timeout"
    );
  });
});
