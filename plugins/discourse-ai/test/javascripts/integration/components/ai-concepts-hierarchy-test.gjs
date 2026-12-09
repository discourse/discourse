import { tracked } from "@glimmer/tracking";
import { click, fillIn, render, select } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AiConceptsHierarchy from "discourse/plugins/discourse-ai/discourse/components/ai-concepts-hierarchy";

function node(id, name, parentId, attrs = {}) {
  return {
    id,
    name,
    slug: name.toLowerCase(),
    status: "active",
    aliases: [],
    parent_id: parentId,
    topics_count: 1,
    usage_count: 1,
    usage_inversion: false,
    ...attrs,
  };
}

function treeNodes() {
  return [
    node(1, "Hosting", null, { topics_count: 10 }),
    node(2, "Docker", 1, { topics_count: 5 }),
    node(3, "Compose", 2),
    node(4, "Networking", 3),
    node(5, "NGINX", 4, {
      topics_count: 40,
      usage_count: 40,
      usage_inversion: true,
      aliases: ["reverse proxy"],
    }),
    node(6, "Email", null),
  ];
}

module("Integration | Component | AiConceptsHierarchy", function (hooks) {
  setupRenderingTest(hooks, { stubRouter: true });

  hooks.beforeEach(function () {
    this.nodes = treeNodes();
    this.reparents = [];

    pretender.get("/admin/plugins/discourse-ai/ai-concepts/tree.json", () =>
      response(200, { nodes: this.nodes, meta: { max_depth: 3 } })
    );
    pretender.put("/admin/plugins/discourse-ai/ai-concepts/5.json", (req) => {
      const parentId = JSON.parse(req.requestBody).ai_concept.parent_id;
      this.reparents.push(parentId);
      this.nodes = this.nodes.map((item) =>
        item.id === 5 ? { ...item, parent_id: parentId } : item
      );
      return response(200, { ai_concept: { id: 5 }, ancestors: [] });
    });
    pretender.get("/admin/plugins/discourse-ai/ai-concepts/5.json", () =>
      response(200, {
        ai_concept: { id: 5, description: "Reverse proxy and web server" },
        neighbor_concepts: [
          { id: 6, name: "Email", similarity: 0.82 },
          { id: 2, name: "Docker", similarity: 0.9 },
        ],
      })
    );
  });

  test("summarises the shape of the taxonomy", async function (assert) {
    await render(<template><AiConceptsHierarchy @view="tree" /></template>);

    assert
      .dom(".ai-concepts-summary__level")
      .exists({ count: 5 }, "shows one bar per level");
    assert
      .dom(".ai-concepts-summary__level.--deep")
      .exists({ count: 1 }, "marks the levels nested too deep");
  });

  test("tree view expands branches and shows only top-level trees at first", async function (assert) {
    await render(<template><AiConceptsHierarchy @view="tree" /></template>);

    assert
      .dom(".ai-concepts-tree__row")
      .exists({ count: 3 }, "shows roots and the children of each tree");

    await click("[data-concept-id='2'] .ai-concepts-tree__toggle");

    assert
      .dom(".ai-concepts-tree__row[data-concept-id='3']")
      .exists("reveals sub-concepts when a branch is expanded");

    await click(".ai-concepts-tree__expand-all");

    assert
      .dom(".ai-concepts-tree__row")
      .exists({ count: 6 }, "expands every branch");
    assert
      .dom("[data-concept-id='5'] .ai-concepts-flag.--inversion")
      .exists("flags usage inversions");
    assert
      .dom("[data-concept-id='5'] .ai-concepts-level.--deep")
      .exists("flags concepts nested too deep");
  });

  test("tree view filters by text, preset, and level while keeping ancestors", async function (assert) {
    await render(<template><AiConceptsHierarchy @view="tree" /></template>);

    await fillIn(".ai-concepts-tree__filter input", "reverse");

    assert
      .dom(".ai-concepts-tree__row")
      .exists({ count: 5 }, "keeps the match and its ancestors");
    assert
      .dom(".ai-concepts-tree__row.--context")
      .exists({ count: 4 }, "marks ancestors as context");

    await fillIn(".ai-concepts-tree__filter input", "");
    await select(".ai-concepts-tree__preset", "standalone");

    assert
      .dom(".ai-concepts-tree__row")
      .exists({ count: 1 }, "applies the preset");
    assert
      .dom(".ai-concepts-tree__row[data-concept-id='6']")
      .exists("shows the standalone concept");

    await select(".ai-concepts-tree__preset", "all");
    await click(".ai-concepts-summary__level[data-level='2']");

    assert
      .dom(".ai-concepts-tree__row:not(.--context)")
      .exists({ count: 1 }, "filters to the selected level");
  });

  test("tree view moves a concept up and reloads", async function (assert) {
    let changed = 0;
    const onChanged = () => changed++;

    await render(
      <template>
        <AiConceptsHierarchy @onChanged={{onChanged}} @view="tree" />
      </template>
    );
    await click(".ai-concepts-tree__expand-all");
    await click("[data-concept-id='5'] .ai-concepts-tree__actions-menu");
    await click(".ai-concepts-tree__move-up-btn");

    assert.deepEqual(this.reparents, [3], "reparents under the grandparent");
    assert.strictEqual(changed, 1, "notifies the owner");
    assert
      .dom("[data-concept-id='5'] .ai-concepts-level")
      .hasText("4", "re-renders from the reloaded tree");

    await click("[data-concept-id='5'] .ai-concepts-tree__actions-menu");
    await click(".ai-concepts-tree__detach-btn");

    assert.deepEqual(this.reparents, [3, null], "detaches to the top level");
  });

  test("depth map lays out trees and inspects the selected concept", async function (assert) {
    const selected = tracked(null);
    const onSelect = (id) => (selected.value = id);

    await render(
      <template>
        <AiConceptsHierarchy
          @onSelect={{onSelect}}
          @selectedId={{selected.value}}
          @view="depth_map"
        />
      </template>
    );

    assert
      .dom(".ai-concepts-depth-map__column")
      .exists({ count: 5 }, "renders one column per level");
    assert
      .dom(".ai-concepts-depth-map__column.--deep")
      .exists({ count: 1 }, "marks the columns nested too deep");
    assert
      .dom(".ai-concepts-depth-map__cell[data-concept-id='6']")
      .doesNotExist("leaves out concepts without sub-concepts");
    assert
      .dom(".ai-concepts-inspector.--empty")
      .exists("prompts for a selection");

    await click(".ai-concepts-depth-map__cell[data-concept-id='5']");

    assert.strictEqual(selected.value, 5, "reports the selection");
    assert
      .dom(".ai-concepts-depth-map__cell[data-concept-id='5']")
      .hasAria("pressed", "true", "marks the selected cell");
    assert
      .dom(".ai-concepts-inspector__name")
      .hasText("NGINX", "inspects the selected concept");
    assert
      .dom(".ai-concepts-inspector__description")
      .hasText("Reverse proxy and web server", "loads the description");
    assert
      .dom(".ai-concepts-inspector__notice")
      .includesText("40×", "explains the usage inversion");
    assert
      .dom(".ai-concepts-inspector__section")
      .includesText("Email", "lists similar concepts from other trees")
      .doesNotIncludeText("Docker", "skips neighbors from the same tree");

    await click(".ai-concepts-inspector__detach-btn");

    assert.deepEqual(this.reparents, [null], "detaches from the inspector");
  });

  test("depth map zooms into a branch", async function (assert) {
    const selected = tracked(2);
    pretender.get("/admin/plugins/discourse-ai/ai-concepts/2.json", () =>
      response(200, { ai_concept: { id: 2 }, neighbor_concepts: [] })
    );

    await render(
      <template>
        <AiConceptsHierarchy @selectedId={{selected.value}} @view="depth_map" />
      </template>
    );
    await click(".ai-concepts-inspector__zoom-btn");

    assert
      .dom(".ai-concepts-depth-map__column")
      .exists({ count: 4 }, "starts at the zoomed concept's level");
    assert
      .dom(".ai-concepts-depth-map__cell[data-concept-id='1']")
      .doesNotExist("hides the ancestors");

    await click(".ai-concepts-depth-map__focus .ai-concepts-lineage__reset");

    assert
      .dom(".ai-concepts-depth-map__column")
      .exists({ count: 5 }, "returns to the full map");
  });

  module("with the new select controls", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("tree view filters by preset", async function (assert) {
      const preset = ".ai-concepts-tree__preset";

      await render(<template><AiConceptsHierarchy @view="tree" /></template>);

      assert.dSelect(preset).hasValue("all");
      assert
        .dSelect(preset)
        .hasLabel(
          i18n("discourse_ai.concepts.hierarchy.tree.presets.all", { count: 6 })
        );
      assert
        .dom(preset)
        .hasAria(
          "label",
          i18n("discourse_ai.concepts.hierarchy.tree.preset_label")
        );

      await dSelect(preset).select("standalone");

      assert.dom(".ai-concepts-tree__row").exists({ count: 1 });
      assert.dom(".ai-concepts-tree__row[data-concept-id='6']").exists();

      await dSelect(preset).select("all");

      assert.dom(".ai-concepts-tree__row").exists({ count: 3 });
    });

    test("depth map changes its scope and metric", async function (assert) {
      const scope = ".ai-concepts-depth-map__scope";
      const metric = ".ai-concepts-depth-map__metric";
      this.nodes = Array.from({ length: 21 }, (_, index) => [
        node(100 + index, `Root ${index}`, null),
        node(200 + index, `Child ${index}`, 100 + index),
      ]).flat();

      await render(
        <template><AiConceptsHierarchy @view="depth_map" /></template>
      );

      assert.dSelect(scope).hasValue("top");
      assert
        .dom(scope)
        .hasAria(
          "label",
          i18n("discourse_ai.concepts.hierarchy.depth_map.scope_label")
        );
      assert.dom(".ai-concepts-depth-map__cell").exists({ count: 24 });

      await dSelect(scope).select("all");

      assert.dom(".ai-concepts-depth-map__cell").exists({ count: 42 });
      assert.dSelect(metric).hasValue("concepts");
      assert
        .dom(metric)
        .hasAria(
          "label",
          i18n("discourse_ai.concepts.hierarchy.depth_map.metric_label")
        );

      await dSelect(metric).select("topics");

      assert.dSelect(metric).hasValue("topics");
      assert.dSelect(scope).hasValue("all");
    });
  });
});
