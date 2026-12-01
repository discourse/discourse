import { render, waitFor, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { publishToMessageBus } from "discourse/tests/helpers/qunit-helpers";
import ChatModalChannelSummary from "discourse/plugins/discourse-ai/discourse/components/modal/chat-modal-channel-summary";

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

module("Integration | Component | ChatModalChannelSummary", function (hooks) {
  setupRenderingTest(hooks);

  test("auto-starts with since last visit, streams cooked markdown, and ignores stale chunks on switch", async function (assert) {
    const requests = [];
    const channelPath = "/discourse-ai/summaries/chat-channel/42";

    pretender.post("/discourse-ai/summarization/channels/42.json", (req) => {
      const body = parsePostData(req.requestBody);
      requests.push(body);
      return response({ success: "OK", request_id: body.request_id });
    });

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(ChatModalChannelSummary, {
      model: { channel: { id: 42, lastVisitMessageId: 100 } },
    });

    await waitFor(".chat-modal-channel-summary .ai-summary__container");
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

    await waitFor(".chat-modal-channel-summary .generated-summary");

    // Switch timeframe mid-stream before the first request finishes
    document.querySelector(".summarization-since .select-kit-header").click();
    await waitFor('.select-kit-row[data-value="24"]');
    document.querySelector('.select-kit-row[data-value="24"]').click();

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
      .dom(".chat-modal-channel-summary .ai-summary__container")
      .exists("ignores stale updates from superseded request");

    // Final update for active request 2
    await publishToMessageBus(channelPath, {
      done: true,
      request_id: requests[1].request_id,
      summary: "**Decisions:** Ship on Friday",
      algorithm: "Test LLM",
    });

    await waitFor(".chat-modal-channel-summary .generated-summary strong");
    assert
      .dom(".chat-modal-channel-summary .generated-summary strong")
      .hasText("Decisions:", "cooks markdown formatting");
    assert
      .dom(".chat-modal-channel-summary .generated-summary")
      .includesText("Ship on Friday");
    assert
      .dom(".chat-modal-channel-summary__model")
      .includesText("Test LLM", "displays model name in footer");
  });

  test("defaults to 24 hours when channel has no unread messages since last visit", async function (assert) {
    const requests = [];
    const channelPath = "/discourse-ai/summaries/chat-channel/7";

    pretender.post("/discourse-ai/summarization/channels/7.json", (req) => {
      const body = parsePostData(req.requestBody);
      requests.push(body);
      return response({ success: "OK", request_id: body.request_id });
    });

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(ChatModalChannelSummary, {
      model: { channel: { id: 7, lastVisitMessageId: null } },
    });

    await waitUntil(() => requests.length === 1);
    await waitForSubscription(channelPath);

    assert.strictEqual(requests[0].since, "24");
    assert.strictEqual(requests[0].after_message_id, undefined);

    await publishToMessageBus(channelPath, {
      done: true,
      request_id: requests[0].request_id,
      summary: "24h recap",
    });
    await waitFor(".chat-modal-channel-summary .generated-summary");

    document.querySelector(".summarization-since .select-kit-header").click();
    await waitFor('.select-kit-row[data-value="24"]');
    assert
      .dom('.select-kit-row[data-value="last_visit"]')
      .doesNotExist(
        "omits Since last visit option when there are no unread messages"
      );
  });

  test("auto-falls back to 24 hours when initial since-last-visit request is empty", async function (assert) {
    const requests = [];
    const channelPath = "/discourse-ai/summaries/chat-channel/9";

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

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(ChatModalChannelSummary, {
      model: { channel: { id: 9, lastVisitMessageId: 55 } },
    });

    await waitUntil(() => requests.length === 2);
    await waitForSubscription(channelPath);

    assert.strictEqual(requests[0].after_message_id, "55");
    assert.strictEqual(requests[1].since, "24");

    await publishToMessageBus(channelPath, {
      done: true,
      request_id: requests[1].request_id,
      summary: "24h fallback recap",
    });

    await waitFor(".chat-modal-channel-summary .generated-summary");
    assert
      .dom(".chat-modal-channel-summary .generated-summary")
      .includesText("24h fallback recap");
  });

  test("shows error message when streaming fails", async function (assert) {
    let requestId;
    const channelPath = "/discourse-ai/summaries/chat-channel/12";

    pretender.post("/discourse-ai/summarization/channels/12.json", (req) => {
      const body = parsePostData(req.requestBody);
      requestId = body.request_id;
      return response({ success: "OK", request_id: requestId });
    });

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(ChatModalChannelSummary, {
      model: { channel: { id: 12, lastVisitMessageId: null } },
    });

    await waitUntil(() => Boolean(requestId));
    await waitForSubscription(channelPath);

    await publishToMessageBus(channelPath, {
      done: true,
      error: true,
      request_id: requestId,
      message: "Generation failed",
    });

    await waitFor(".chat-modal-channel-summary .alert-error");
    assert
      .dom(".chat-modal-channel-summary .alert-error")
      .hasText("Generation failed");
  });
});
