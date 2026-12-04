import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import form from "discourse/tests/helpers/form-kit-helper";
import AiAgentToolsModal from "discourse/plugins/discourse-ai/discourse/components/modal/ai-agent-tools-modal";

module("Integration | Component | AiAgentToolsModal", function (hooks) {
  setupRenderingTest(hooks);

  test("restoring the forced tool strategy clears the draft change", async function (assert) {
    const tools = [{ id: "ListCategories", name: "Categories" }];
    const selection = ["ListCategories"];
    const model = {
      tools,
      selection,
      forceableTools: tools,
      forcedToolStrategies: [
        { id: -1, name: "All replies" },
        { id: 1, name: "First reply" },
      ],
      data: {
        tools: selection,
        forcedTools: selection,
        forced_tool_count: -1,
        toolOptions: {},
        require_approval: false,
      },
    };

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiAgentToolsModal, { model });
    await settled();
    await click('[data-tools-view="selected"]');

    const strategy = form(".ai-agent-tools-modal form").field(
      "forced_tool_count"
    );
    const apply = assert.dom(".ai-agent-tools-modal__apply");
    await strategy.select(1);
    apply.isNotDisabled();
    await strategy.select(-1);
    apply.isDisabled();
  });
});
