import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatChannelSummaryButton from "discourse/plugins/discourse-ai/discourse/components/chat-channel-summary-button";

module("Integration | Component | ChatChannelSummaryButton", function (hooks) {
  setupRenderingTest(hooks);

  test("toggles the inline summary panel and reflects active state", async function (assert) {
    const channel = { id: 5, messageListMeta: { can_summarize_chat: true } };
    const outletArgs = { channel };
    const summaryService = this.owner.lookup("service:chat-channel-summary");

    await render(
      <template>
        <ChatChannelSummaryButton @outletArgs={{outletArgs}} />
      </template>
    );

    assert
      .dom(".c-navbar__ai-summary-btn")
      .exists()
      .doesNotHaveClass("active")
      .hasAttribute("aria-pressed", "false");

    await click(".c-navbar__ai-summary-btn");

    assert.true(summaryService.isOpenFor(5));
    assert
      .dom(".c-navbar__ai-summary-btn")
      .hasClass("active")
      .hasAttribute("aria-pressed", "true");

    await click(".c-navbar__ai-summary-btn");

    assert.false(summaryService.isOpenFor(5));
    assert
      .dom(".c-navbar__ai-summary-btn")
      .doesNotHaveClass("active")
      .hasAttribute("aria-pressed", "false");
  });

  test("hides button when drawer is collapsed", async function (assert) {
    const chatStateManager = this.owner.lookup("service:chat-state-manager");
    chatStateManager.storeAppURL("/");
    chatStateManager.didOpenDrawer();
    chatStateManager.didCollapseDrawer();

    const outletArgs = {
      channel: { id: 5, messageListMeta: { can_summarize_chat: true } },
    };

    await render(
      <template>
        <ChatChannelSummaryButton @outletArgs={{outletArgs}} />
      </template>
    );

    assert
      .dom(".c-navbar__ai-summary-btn")
      .doesNotExist("the drawer is collapsed");
  });

  test("hides button when the channel is ineligible", async function (assert) {
    const outletArgs = {
      channel: { id: 5, messageListMeta: { can_summarize_chat: false } },
    };

    await render(
      <template>
        <ChatChannelSummaryButton @outletArgs={{outletArgs}} />
      </template>
    );

    assert
      .dom(".c-navbar__ai-summary-btn")
      .doesNotExist("the channel does not have enough messages to summarize");
  });
});
