import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";
import AiLogRetentionModal from "discourse/plugins/discourse-ai/discourse/components/modal/ai-log-retention-modal";

const RETENTION_URL = "/admin/plugins/discourse-ai/ai-logs/retention.json";
const WARNING = ".ai-log-retention-modal .alert-warning";
const PREVIEW = ".ai-log-retention-modal__preview";

module("Integration | Component | AiLogRetentionModal", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(async function () {
    pretender.put(RETENTION_URL, (request) => {
      this.sent = parsePostData(request.requestBody);
      return response({ retention: { detailed_days: 7, summary_days: 90 } });
    });
    await render(<template><DialogHolder /><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiLogRetentionModal, {
      model: {
        retention: { detailed_days: 30, summary_days: 90 },
        storage: { total_bytes: 1536 },
        onSave: (retention) => (this.saved = retention),
      },
    });
    await settled();

    this.enter = async (detailed, summary) => {
      await formKit().field("detailed_days").fillIn(detailed);
      await formKit().field("summary_days").fillIn(summary);
    };
  });

  // parity: plugin-ai.logs.retention.preview
  test("says in words how long logs are kept", async function (assert) {
    const text = (key, days) =>
      i18n(`discourse_ai.logs.retention.lifecycle.${key}`, days);

    assert.dom(PREVIEW).hasText(text("finite", { detailed: 30, summary: 90 }));

    await this.enter("0", "90");
    assert.dom(PREVIEW).hasText(text("detail_until_delete", { summary: 90 }));

    await this.enter("30", "0");
    assert.dom(PREVIEW).hasText(text("summary_forever", { detailed: 30 }));

    await this.enter("0", "0");
    assert.dom(PREVIEW).hasText(text("complete_forever"));
  });

  // parity: plugin-ai.logs.retention.shortening
  test("warns only when a change deletes logs sooner", async function (assert) {
    assert.dom(WARNING).doesNotExist();

    await this.enter("60", "120");
    assert.dom(WARNING).doesNotExist("logs are kept longer");

    await this.enter("30", "60");
    assert.dom(WARNING).exists("summaries go sooner");

    await this.enter("30", "0");
    assert.dom(WARNING).doesNotExist("0 keeps summaries forever");

    await this.enter("0", "90");
    assert.dom(WARNING).doesNotExist("0 keeps payloads as long as summaries");
  });

  // parity: plugin-ai.logs.retention.save
  test("saves the days and closes", async function (assert) {
    await this.enter("7", "90");
    await formKit().submit();

    assert.deepEqual(this.sent, { detailed_days: "7", summary_days: "90" });
    assert.deepEqual(this.saved, { detailed_days: 7, summary_days: 90 });
    assert.dom(".ai-log-retention-modal").doesNotExist();
  });

  // parity: plugin-ai.logs.retention.order
  test("doesn't save summaries that go before their payloads", async function (assert) {
    await this.enter("30", "7");
    await formKit().submit();

    assert
      .form()
      .field("summary_days")
      .hasError(i18n("discourse_ai.logs.retention.invalid_order"));
    assert.strictEqual(this.sent, undefined);
  });

  // parity: plugin-ai.logs.retention.refused
  test("shows why the days weren't saved and stays open", async function (assert) {
    pretender.put(RETENTION_URL, () =>
      response(422, { errors: ["Too short"] })
    );
    await this.enter("7", "90");
    await formKit().submit();

    assert.dom(".dialog-body").includesText("Too short");
    assert.form().field("detailed_days").hasValue("7");
  });
});
