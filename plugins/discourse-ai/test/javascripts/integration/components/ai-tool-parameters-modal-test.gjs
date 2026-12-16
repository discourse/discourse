import { findAll, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import AiToolParametersModal from "discourse/plugins/discourse-ai/discourse/components/modal/ai-tool-parameters-modal";

/** The labels of the open select's options. */
function optionLabels() {
  return findAll("[role='option']").map((row) => row.textContent.trim());
}

module("Integration | Component | AiToolParametersModal", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
  });

  test("offers the parameter types, keeping a held integer or legacy item type", async function (assert) {
    const model = {
      parameters: [
        { name: "amount", type: "integer", description: "Amount" },
        { name: "dates", type: "array", item_type: "date", description: "D" },
      ],
      onApply() {},
    };
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiToolParametersModal, { model });
    await settled();

    const type = dSelect("[data-name='parameters.0.type'] .d-select");
    await type.open();
    assert.deepEqual(
      optionLabels(),
      ["string", "number", "boolean", "array", "integer"],
      "a held integer type stays listed"
    );
    await type.close();

    const itemType = dSelect("[data-name='parameters.1.item_type'] .d-select");
    await itemType.open();
    assert.deepEqual(
      optionLabels().slice(-4),
      ["string", "number", "boolean", "date"],
      "a held legacy item type stays listed"
    );
  });
});
