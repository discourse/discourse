import { click, findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";
import AiLogDetailModal from "discourse/plugins/discourse-ai/discourse/components/modal/ai-log-detail-modal";

module("Integration | Component | AiLogDetailModal", function (hooks) {
  setupRenderingTest(hooks);

  test("renders incomplete outcomes, raw stop reasons, and explicit zero reasoning tokens", async function (assert) {
    pretender.get("/admin/plugins/discourse-ai/ai-logs/1.json", () =>
      response({
        id: 1,
        outcome: "empty",
        response_status: 200,
        reasoning_tokens: 0,
        stop_reason: "length",
      })
    );
    const model = { logId: 1 };
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiLogDetailModal, { model });
    await settled();
    assert
      .dom(".ai-log-detail-modal__metadata")
      .includesText(
        "Empty response (200)",
        "the server outcome is used in details"
      );
    assert
      .dom(".ai-log-detail-modal__metadata-reasoning dd")
      .hasText("0", "explicit zero reasoning usage is retained in details");
    assert
      .dom(".ai-log-detail-modal__metadata-stop-reason dd")
      .hasText("length", "the raw provider stop reason is shown");
  });

  test("omits absent provider metadata", async function (assert) {
    pretender.get("/admin/plugins/discourse-ai/ai-logs/1.json", () =>
      response({ id: 1, outcome: "successful", response_status: 200 })
    );
    const model = { logId: 1 };
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiLogDetailModal, { model });
    await settled();
    assert
      .dom(".ai-log-detail-modal__metadata-reasoning")
      .doesNotExist("unknown reasoning usage is omitted");
    assert
      .dom(".ai-log-detail-modal__metadata-stop-reason")
      .doesNotExist("unknown stop reasons are omitted");
  });

  // parity: plugin-ai.logs.detail.attempts
  test("lists the attempts behind a retried request", async function (assert) {
    pretender.get("/admin/plugins/discourse-ai/ai-logs/1.json", () =>
      response({
        id: 1,
        outcome: "successful",
        response_status: 200,
        request_attempts: [
          { status: 0, delay_ms: 100 },
          { status: 429, delay_ms: 2000 },
        ],
      })
    );
    const model = { logId: 1 };
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiLogDetailModal, { model });
    await settled();

    await click(".ai-log-detail-modal__tab-list .btn:last-child");

    assert.deepEqual(
      findAll(".ai-log-detail-modal__attempts li").map((attempt) =>
        attempt.textContent.trim()
      ),
      [
        i18n("discourse_ai.logs.detail.attempt", {
          status: i18n("discourse_ai.logs.detail.network_error"),
          delay: 100,
        }),
        i18n("discourse_ai.logs.detail.attempt", { status: 429, delay: 2000 }),
      ]
    );
  });

  // parity: plugin-ai.logs.detail.retry
  test("offers to try again when a log can't be loaded", async function (assert) {
    pretender.get("/admin/plugins/discourse-ai/ai-logs/1.json", () =>
      response(500, {})
    );
    const model = { logId: 1 };
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiLogDetailModal, { model });
    await settled();
    assert
      .dom(".ai-log-detail-modal__error p")
      .hasText(i18n("discourse_ai.logs.detail.generic_load_error"));

    pretender.get("/admin/plugins/discourse-ai/ai-logs/1.json", () =>
      response({ id: 1, outcome: "successful", feature_name: "summarize" })
    );
    await click(".ai-log-detail-modal__error .btn");

    assert.dom(".ai-log-detail-modal__metadata").includesText("summarize");
  });

  // parity: plugin-ai.logs.detail.deleted
  test("says when a linked log is gone", async function (assert) {
    pretender.get("/admin/plugins/discourse-ai/ai-logs/1.json", () =>
      response(404, {})
    );
    const model = { logId: 1 };
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiLogDetailModal, { model });
    await settled();

    assert
      .dom(".ai-log-detail-modal__error p")
      .hasText(i18n("discourse_ai.logs.detail.load_error"));
  });
});
