import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatChannelSummaryButton from "discourse/plugins/discourse-ai/discourse/components/chat-channel-summary-button";
import ChatModalChannelSummary from "discourse/plugins/discourse-ai/discourse/components/modal/chat-modal-channel-summary";

module("Integration | Component | ChatChannelSummaryButton", function (hooks) {
  setupRenderingTest(hooks);

  test("renders button and opens ChatModalChannelSummary with channel", async function (assert) {
    const channel = { id: 5, lastVisitMessageId: 10 };
    const outletArgs = { channel };
    const modal = this.owner.lookup("service:modal");
    const showStub = sinon.stub(modal, "show");

    await render(
      <template>
        <ChatChannelSummaryButton @outletArgs={{outletArgs}} />
      </template>
    );

    assert.dom(".c-navbar__ai-summary-btn").exists();

    await click(".c-navbar__ai-summary-btn");

    assert.true(showStub.calledOnce);
    assert.deepEqual(showStub.firstCall.args, [
      ChatModalChannelSummary,
      { model: { channel } },
    ]);
  });

  test("hides button when drawer is collapsed", async function (assert) {
    const chatStateManager = this.owner.lookup("service:chat-state-manager");
    chatStateManager.storeAppURL("/");
    chatStateManager.didOpenDrawer();
    chatStateManager.didCollapseDrawer();

    const outletArgs = { channel: { id: 5 } };

    await render(
      <template>
        <ChatChannelSummaryButton @outletArgs={{outletArgs}} />
      </template>
    );

    assert.dom(".c-navbar__ai-summary-btn").doesNotExist();
  });
});
