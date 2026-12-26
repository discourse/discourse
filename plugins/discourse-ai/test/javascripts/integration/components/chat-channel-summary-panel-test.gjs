import { tracked } from "@glimmer/tracking";
import {
  click,
  render,
  settled,
  triggerKeyEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import ChatChannelSummaryButton from "discourse/plugins/discourse-ai/discourse/components/chat-channel-summary-button";
import ChatChannelSummaryPanel from "discourse/plugins/discourse-ai/discourse/components/chat-channel-summary-panel";

function publishUnsettled(channelPath, payload) {
  return Promise.allSettled(
    window.MessageBus.callbacks
      .filter((callback) => callback.channel === channelPath)
      .map((callback) => callback.func(payload))
  );
}

async function waitForSubscription(channelPath) {
  await waitUntil(() =>
    window.MessageBus.callbacks.some((cb) => cb.channel === channelPath)
  );
}

module("Integration | Component | ChatChannelSummaryPanel", function (hooks) {
  setupRenderingTest(hooks);

  test("auto-starts with since last visit, streams cooked markdown, and ignores stale chunks on switch", async function (assert) {
    const requests = [];
    const channelPath = "/discourse-ai/summaries/chat-channel/42";
    const outletArgs = { channel: { id: 42, lastVisitMessageId: 100 } };

    pretender.post("/discourse-ai/summarization/channels/42.json", (req) => {
      const body = parsePostData(req.requestBody);
      requests.push(body);
      return response({ success: "OK", request_id: body.request_id });
    });

    const summaryService = this.owner.lookup("service:chat-channel-summary");

    await render(
      <template>
        <DMenus />
        <ChatChannelSummaryPanel @outletArgs={{outletArgs}} />
      </template>
    );

    summaryService.open(42);

    await waitFor(".chat-channel-summary-panel .ai-summary__container");
    await waitUntil(() => requests.length === 1);
    await waitForSubscription(channelPath);

    assert.strictEqual(requests.length, 1, "starts summary automatically");
    assert.strictEqual(
      requests[0].after_message_id,
      "100",
      "requests messages after lastVisitMessageId"
    );
    assert.strictEqual(requests[0].stream, "true", "enables streaming");

    await publishToMessageBus(channelPath, {
      done: false,
      request_id: requests[0].request_id,
      summary: "**Partial**",
    });

    await waitFor(".chat-channel-summary-panel .generated-summary");

    // Switch timeframe mid-stream before the first request finishes
    document
      .querySelector(".chat-channel-summary-panel__timeframe-trigger")
      .click();
    await waitFor('[data-timeframe="24"]');
    document.querySelector('[data-timeframe="24"]').click();

    await waitUntil(() => requests.length === 2);
    await waitForSubscription(channelPath);
    assert.strictEqual(requests[1].since, "24");

    // Stale completion from request 1 must be ignored (loading skeleton stays mounted)
    await publishUnsettled(channelPath, {
      done: true,
      request_id: requests[0].request_id,
      summary: "Stale summary from request 1",
    });

    assert
      .dom(".chat-channel-summary-panel .ai-summary__container")
      .exists("ignores stale updates from superseded request");

    // Final update for active request 2
    await publishToMessageBus(channelPath, {
      done: true,
      request_id: requests[1].request_id,
      summary: "**Decisions:** Ship on Friday",
      algorithm: "Test LLM",
    });

    await waitFor(".chat-channel-summary-panel .generated-summary strong");
    assert
      .dom(".chat-channel-summary-panel .generated-summary strong")
      .hasText("Decisions:", "cooks markdown formatting");
    assert
      .dom(".chat-channel-summary-panel .generated-summary")
      .includesText("Ship on Friday");
    assert
      .dom(".chat-channel-summary-panel__model")
      .includesText("Test LLM", "displays model name");
  });

  test("defaults to 24 hours when channel has no unread messages since last visit", async function (assert) {
    const requests = [];
    const channelPath = "/discourse-ai/summaries/chat-channel/7";
    const outletArgs = { channel: { id: 7, lastVisitMessageId: null } };

    pretender.post("/discourse-ai/summarization/channels/7.json", (req) => {
      const body = parsePostData(req.requestBody);
      requests.push(body);
      return response({ success: "OK", request_id: body.request_id });
    });

    await render(
      <template>
        <DMenus />
        <ChatChannelSummaryPanel @outletArgs={{outletArgs}} />
      </template>
    );

    this.owner.lookup("service:chat-channel-summary").open(7);

    await waitUntil(() => requests.length === 1);
    await waitForSubscription(channelPath);

    assert.strictEqual(requests[0].since, "24");
    assert.strictEqual(requests[0].after_message_id, undefined);

    await publishToMessageBus(channelPath, {
      done: true,
      request_id: requests[0].request_id,
      summary: "24h recap",
    });
    await waitFor(".chat-channel-summary-panel .generated-summary");

    await click(".chat-channel-summary-panel__timeframe-trigger");
    await waitFor('[data-timeframe="24"]');
    assert
      .dom('[data-timeframe="last_visit"]')
      .doesNotExist(
        "omits Since last visit option when there are no unread messages"
      );
  });

  test("auto-falls back to 24 hours when initial since-last-visit request is empty", async function (assert) {
    const requests = [];
    const channelPath = "/discourse-ai/summaries/chat-channel/9";
    const outletArgs = { channel: { id: 9, lastVisitMessageId: 55 } };

    pretender.post("/discourse-ai/summarization/channels/9.json", (req) => {
      const body = parsePostData(req.requestBody);
      requests.push(body);
      if (body.after_message_id) {
        return response({
          empty: true,
          done: true,
          summary: "There were no messages during the selected period.",
        });
      }
      return response({ success: "OK", request_id: body.request_id });
    });

    await render(
      <template>
        <DMenus />
        <ChatChannelSummaryPanel @outletArgs={{outletArgs}} />
      </template>
    );

    this.owner.lookup("service:chat-channel-summary").open(9);

    await waitUntil(() => requests.length === 2);
    await waitForSubscription(channelPath);

    assert.strictEqual(requests[0].after_message_id, "55");
    assert.strictEqual(requests[1].since, "24");

    await publishToMessageBus(channelPath, {
      done: true,
      request_id: requests[1].request_id,
      summary: "24h fallback recap",
    });

    await waitFor(".chat-channel-summary-panel .generated-summary");
    assert
      .dom(".chat-channel-summary-panel .generated-summary")
      .includesText("24h fallback recap");
  });

  test("closes via close button and Escape key", async function (assert) {
    let requestId;
    const channelPath = "/discourse-ai/summaries/chat-channel/12";
    const outletArgs = { channel: { id: 12, lastVisitMessageId: null } };

    pretender.post("/discourse-ai/summarization/channels/12.json", (req) => {
      const body = parsePostData(req.requestBody);
      requestId = body.request_id;
      return response({ success: "OK", request_id: requestId });
    });

    const summaryService = this.owner.lookup("service:chat-channel-summary");

    await render(
      <template>
        <DMenus />
        <ChatChannelSummaryPanel @outletArgs={{outletArgs}} />
      </template>
    );

    summaryService.open(12);

    await waitUntil(() => Boolean(requestId));
    await waitForSubscription(channelPath);

    await publishToMessageBus(channelPath, {
      done: true,
      request_id: requestId,
      summary: "Done",
    });
    await waitFor(".chat-channel-summary-panel .generated-summary");

    await click(".chat-channel-summary-panel__close");
    assert.dom(".chat-channel-summary-panel").doesNotExist();
    assert.false(summaryService.isOpenFor(12));

    // Reopen and close with Escape
    requestId = null;
    summaryService.open(12);
    await waitUntil(() => Boolean(requestId));
    await waitForSubscription(channelPath);
    await publishToMessageBus(channelPath, {
      done: true,
      request_id: requestId,
      summary: "Done again",
    });
    await waitFor(".chat-channel-summary-panel .generated-summary");

    await triggerKeyEvent(
      ".chat-channel-summary-panel__close",
      "keydown",
      "Escape"
    );
    assert.dom(".chat-channel-summary-panel").doesNotExist();
    assert.false(summaryService.isOpenFor(12));
  });

  test("shows error message when streaming fails", async function (assert) {
    let requestId;
    const channelPath = "/discourse-ai/summaries/chat-channel/15";
    const outletArgs = { channel: { id: 15, lastVisitMessageId: null } };

    pretender.post("/discourse-ai/summarization/channels/15.json", (req) => {
      const body = parsePostData(req.requestBody);
      requestId = body.request_id;
      return response({ success: "OK", request_id: requestId });
    });

    await render(
      <template>
        <DMenus />
        <ChatChannelSummaryPanel @outletArgs={{outletArgs}} />
      </template>
    );

    this.owner.lookup("service:chat-channel-summary").open(15);

    await waitUntil(() => Boolean(requestId));
    await waitForSubscription(channelPath);

    await publishToMessageBus(channelPath, {
      done: true,
      error: true,
      request_id: requestId,
      message: "Generation failed",
    });

    await waitFor(".chat-channel-summary-panel .alert-error");
    assert
      .dom(".chat-channel-summary-panel .alert-error")
      .hasText("Generation failed");
  });

  test("closes cleanly when switching channels and stays closed on return", async function (assert) {
    const channelA = {
      id: 21,
      lastVisitMessageId: null,
      messageListMeta: { can_summarize_chat: true },
    };
    const channelB = {
      id: 22,
      lastVisitMessageId: null,
      messageListMeta: { can_summarize_chat: true },
    };
    const activeChannel = tracked(channelA);

    pretender.post("/discourse-ai/summarization/channels/21.json", () => {
      return response({
        done: true,
        summary: "Channel A summary",
      });
    });

    const summaryService = this.owner.lookup("service:chat-channel-summary");

    await render(
      <template>
        <DMenus />
        <ChatChannelSummaryButton
          @outletArgs={{hash channel=activeChannel.value}}
        />
        {{#each (array activeChannel.value) as |channel|}}
          <ChatChannelSummaryPanel @outletArgs={{hash channel=channel}} />
        {{/each}}
      </template>
    );

    await click(".c-navbar__ai-summary-btn");
    await waitFor(".chat-channel-summary-panel .generated-summary");
    assert.true(summaryService.isOpenFor(21));

    activeChannel.value = channelB;
    await settled();

    assert.dom(".chat-channel-summary-panel").doesNotExist();
    assert.false(summaryService.isOpenFor(21));
    assert.false(summaryService.isOpenFor(22));

    activeChannel.value = channelA;
    await settled();

    assert
      .dom(".chat-channel-summary-panel")
      .doesNotExist("does not reopen when returning to the previous channel");
  });
});
