import { fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import WorkflowsTemplates from "discourse/plugins/discourse-workflows/admin/components/workflows/templates";

const TEMPLATES = [
  {
    id: "bump-topic",
    name: "Bump topic",
    description: "Bumps a topic",
    available: true,
    plugins: [],
    missing_requirements: [],
  },
  {
    id: "auto-tag-topics",
    name: "Auto-tag topics",
    description: "Tags new topics",
    available: false,
    plugins: [],
    missing_requirements: [{ node_type: "action:ai_agent" }],
  },
];

module("Integration | Component | Workflows | Templates", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-workflows.templates.list
  test("lists templates and disables those with missing requirements", async function (assert) {
    await render(
      <template><WorkflowsTemplates @templates={{TEMPLATES}} /></template>
    );

    assert.dom(".d-table__overview-name").exists({ count: 2 });
    assert.dom(".d-table__row:nth-child(1) .btn").isEnabled();
    assert.dom(".d-table__row:nth-child(2) .btn").isDisabled();
    assert
      .dom(".d-table__row:nth-child(2) .workflows-templates__requirement")
      .includesText("action:ai_agent");
  });

  // parity: plugin-workflows.templates.filter
  test("filters templates by name", async function (assert) {
    await render(
      <template><WorkflowsTemplates @templates={{TEMPLATES}} /></template>
    );

    await fillIn(".d-filter-controls input", "bump");

    assert.dom(".d-table__overview-name").exists({ count: 1 });
    assert.dom(".d-table__overview-name").hasText("Bump topic");
  });
});
