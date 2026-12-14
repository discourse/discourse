import {
  click,
  fillIn,
  focus,
  render,
  settled,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import form from "discourse/tests/helpers/form-kit-helper";
import AiAgentToolsModal from "discourse/plugins/discourse-ai/discourse/components/modal/ai-agent-tools-modal";

module("Integration | Component | AiAgentToolsModal", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    const tools = [{ id: "ListCategories", name: "Categories" }];
    this.model = {
      tools,
      selection: [],
      forceableTools: tools,
      data: { forcedTools: [], forced_tool_count: -1, toolOptions: {} },
    };
  });

  test("enter in the catalog search leaves pending changes in the modal", async function (assert) {
    this.model.onApply = () => assert.step("apply");
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiAgentToolsModal, {
      model: this.model,
    });
    await settled();

    await click('[data-tool-id="ListCategories"]');
    const search = '.ai-agent-tools-modal input[type="search"]';
    await focus(search);
    await triggerKeyEvent(search, "keydown", "Enter");

    assert.dom(search).isFocused();
    assert.dom(".ai-agent-tools-modal__apply").isNotDisabled();
    assert.verifySteps([]);
  });

  test("restoring the default approval setting clears the draft change", async function (assert) {
    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiAgentToolsModal, {
      model: this.model,
    });
    await settled();

    const approval = ".ai-agent-tools-modal__policy input";
    const apply = assert.dom(".ai-agent-tools-modal__apply");
    await click(approval);
    apply.isNotDisabled();
    await click(approval);
    apply.isDisabled();
  });

  test("checking all matches in an MCP group leaves other tools unchanged", async function (assert) {
    const mcpServer = { id: 1, name: "HubSpot" };
    this.model.tools = [
      ...this.model.tools,
      { id: "GetTopicProperties", name: "Get topic properties" },
      { id: "mcp-1:get_properties", name: "Get properties", mcpServer },
      { id: "mcp-1:search_properties", name: "Search properties", mcpServer },
      { id: "mcp-1:create_record", name: "Create record", mcpServer },
    ];
    this.model.selection = ["ListCategories"];
    this.model.onApply = (selection) => {
      assert.deepEqual(selection.sort(), [
        "ListCategories",
        "mcp-1:get_properties",
        "mcp-1:search_properties",
      ]);
      assert.step("applied");
    };

    await render(<template><ModalContainer /></template>);
    this.owner.lookup("service:modal").show(AiAgentToolsModal, {
      model: this.model,
    });
    await settled();

    await click('[data-tool-group="mcp-1"]');
    await fillIn('.ai-agent-tools-modal input[type="search"]', "properties");
    await click(".ai-agent-tools-modal__group-checkbox input");
    await click('[data-tools-view="selected"]');

    assert.dom(".ai-agent-tools-modal__selected-table").includesText("HubSpot");
    await click(".ai-agent-tools-modal__apply");
    assert.verifySteps(["applied"]);
  });

  test("restoring the forced tool strategy clears the draft change", async function (assert) {
    const selection = ["ListCategories"];
    const model = {
      ...this.model,
      selection,
      forcedToolStrategies: [
        { id: -1, name: "All replies" },
        { id: 1, name: "First reply" },
      ],
      data: {
        ...this.model.data,
        forcedTools: selection,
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
