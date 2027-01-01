import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AiThemeTranslationModal from "discourse/plugins/discourse-ai/discourse/components/modal/ai-theme-translation-modal";
import AiThemeTranslate from "discourse/plugins/discourse-ai/discourse/connectors/admin-customize-theme-translation-selector/ai-theme-translate";

module("Integration | Connector | AiThemeTranslate", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-ai.theme-translate.gating
  test("is offered only while AI and AI translation are both enabled", function (assert) {
    const shouldRender = () =>
      AiThemeTranslate.shouldRender({}, { siteSettings: this.siteSettings });

    this.siteSettings.discourse_ai_enabled = true;
    this.siteSettings.ai_translation_enabled = true;
    assert.true(shouldRender(), "both on");

    this.siteSettings.ai_translation_enabled = false;
    assert.false(shouldRender(), "translation off");

    this.siteSettings.ai_translation_enabled = true;
    this.siteSettings.discourse_ai_enabled = false;
    assert.false(shouldRender(), "AI off");
  });

  // parity: plugin-ai.theme-translate.opens-modal
  test("opens the translation modal for the theme and locale", async function (assert) {
    const show = sinon.stub(this.owner.lookup("service:modal"), "show");
    this.outletArgs = { theme: { id: 7 }, locale: "fr" };

    await render(
      <template><AiThemeTranslate @outletArgs={{this.outletArgs}} /></template>
    );
    await click(".ai-theme-translate");

    assert.true(show.calledOnce);
    assert.strictEqual(show.firstCall.args[0], AiThemeTranslationModal);
    assert.deepEqual(show.firstCall.args[1], {
      model: { theme: { id: 7 }, locale: "fr" },
    });
  });
});
