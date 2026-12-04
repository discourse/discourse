import {
  click,
  focus,
  render,
  settled,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import dSelect from "discourse/tests/helpers/d-select-helper";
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

  module("with the new select controls", function (selectHooks) {
    selectHooks.beforeEach(function () {
      this.owner.lookup("service:site-settings").enable_new_select_controls =
        true;
    });

    test("the selected tools can be limited to a group and back", async function (assert) {
      const tools = [
        { id: "ListCategories", name: "Categories" },
        { id: "custom-1", name: "Moon phase" },
      ];
      await render(<template><ModalContainer /></template>);
      this.owner.lookup("service:modal").show(AiAgentToolsModal, {
        model: {
          ...this.model,
          tools,
          selection: tools.map(({ id }) => id),
        },
      });
      await settled();
      await click('[data-tools-view="selected"]');

      const groups = ".ai-agent-tools-modal__review-groups";
      const group = dSelect(groups);
      const rows = ".ai-agent-tools-modal__selected-table tbody tr";
      assert.dom(rows).exists({ count: 2 });
      assert.dSelect(groups).hasLabel("All groups");

      await group.open();
      await group.selectByName("Custom tools");
      assert.dom(rows).exists({ count: 1 });
      assert.dom(rows).includesText("Moon phase");

      await group.open();
      await group.selectByName("All groups");
      assert.dom(rows).exists({ count: 2 });
    });
  });
});
