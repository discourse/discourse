import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import SiteSetting from "discourse/admin/models/site-setting";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";
import { getSettingGroupsForFeature } from "discourse/plugins/discourse-ai/discourse/lib/ai-feature-setting-groups";
import FeatureEditor from "discourse/plugins/discourse-ai/discourse/templates/admin-plugins/show/discourse-ai-features/edit";

const SCAN_URL = "/review/bulk/scan.json";
const SUGGESTIONS = "ai_reviewable_action_suggestions_enabled";
const INSTRUCTIONS = "ai_reviewable_action_custom_instructions";

module("Integration | Component | AiFeatureEditor", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(async function () {
    sinon.stub(this.owner.lookup("service:router"), "refresh");
    const toasts = this.owner.lookup("service:toasts");
    this.lastToast = () => toasts.activeToasts.at(-1)?.options.data;

    const formData = {
      [SUGGESTIONS]: true,
      ai_reviewable_action_decision_model: "3",
      [INSTRUCTIONS]: "Saved",
    };
    const types = ["bool", "enum", "string"];
    const settings = Object.keys(formData).map((setting, index) =>
      SiteSetting.create({
        setting,
        description: setting,
        type: types[index],
        value: formData[setting],
        default: "",
        valid_values: [{ name: "Fast decisions", value: "3" }],
      })
    );
    const model = {
      id: 1,
      module_name: "review_queue",
      feature_settings: settings,
      settingGroups: getSettingGroupsForFeature("review_queue"),
      formData,
      reviewScanSummary: { counts: { uncertain: 4 } },
    };
    const controller = this.owner.lookup(
      "controller:admin-plugins/show/discourse-ai-features/edit"
    );
    controller.model = model;
    controller.settings = settings;

    await render(
      <template>
        <FeatureEditor @controller={{controller}} @model={{model}} />
      </template>
    );
  });

  // parity: plugin-ai.features.review-queue.rescan-offer
  test("offers to re-scan uncertain items only while suggestions are on", async function (assert) {
    assert
      .dom("[data-name='rescanUncertain']")
      .includesText(
        i18n("discourse_ai.review_scan.admin.rescan_uncertain", { count: 4 })
      );

    await formKit().field(SUGGESTIONS).toggle();

    assert.dom("[data-name='rescanUncertain']").doesNotExist();
  });

  // parity: plugin-ai.features.review-queue.rescan
  test("starts a re-scan along with the save when asked to", async function (assert) {
    let sent;
    pretender.post(SCAN_URL, (request) => {
      sent = parsePostData(request.requestBody);
      return response({});
    });

    await formKit().field("rescanUncertain").toggle();
    await formKit().submit();

    assert.deepEqual(sent, { operation: "rescan" });
    assert.strictEqual(
      this.lastToast()?.message,
      i18n("discourse_ai.review_scan.admin.saved_and_rescanning")
    );
  });

  // parity: plugin-ai.features.review-queue.rescan-failed
  test("says when the settings were saved but the re-scan didn't start", async function (assert) {
    pretender.post(SCAN_URL, () => response(500, {}));

    await formKit().field("rescanUncertain").toggle();
    await formKit().submit();

    assert.strictEqual(
      this.lastToast()?.message,
      i18n("discourse_ai.review_scan.admin.rescan_failed")
    );
  });

  // parity: plugin-ai.features.edit.save-refused
  test("shows why a setting wasn't saved and keeps the draft", async function (assert) {
    pretender.put(`/admin/site_settings/${INSTRUCTIONS}`, () =>
      response(422, { errors: [`${INSTRUCTIONS}: Too long`] })
    );
    const input = `[data-name='${INSTRUCTIONS}'] input`;

    await fillIn(input, "Draft");
    await click(".form-kit__button[type='submit']");

    assert.form().field(INSTRUCTIONS).hasError("Too long");
    assert.dom(input).hasValue("Draft");
    assert.strictEqual(
      this.lastToast()?.message,
      i18n("discourse_ai.features.settings_save_error")
    );
  });
});
