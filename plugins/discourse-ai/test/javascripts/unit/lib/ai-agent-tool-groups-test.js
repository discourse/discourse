import { module, test } from "qunit";
import { groupAgentTools } from "discourse/plugins/discourse-ai/discourse/lib/ai-agent-tool-groups";

module("Unit | Lib | ai-agent-tool-groups", function () {
  test("groups tools in browsers without Map.groupBy", function (assert) {
    const descriptor = Object.getOwnPropertyDescriptor(Map, "groupBy");
    delete Map.groupBy;

    try {
      const groups = groupAgentTools([
        { id: "ListCategories", name: "Categories" },
        { id: "Search", name: "Search" },
        { id: "Read", name: "Read" },
        { id: "CreateWorkflow", name: "Create Workflow" },
        { id: "GenerateWorkflow", name: "Generate Workflow" },
        { id: "WorkflowNodeCatalog", name: "Workflow Node Catalog" },
      ]);

      assert.deepEqual(
        groups.map(({ id, tools }) => [id, tools.map((tool) => tool.id)]),
        [
          ["content", ["Search", "Read"]],
          ["categories_tags", ["ListCategories"]],
          [
            "workflows",
            ["CreateWorkflow", "GenerateWorkflow", "WorkflowNodeCatalog"],
          ],
        ]
      );
    } finally {
      if (descriptor) {
        Object.defineProperty(Map, "groupBy", descriptor);
      }
    }
  });
});
