import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import {
  buildConceptForest,
  layoutDepthMap,
} from "discourse/plugins/discourse-ai/discourse/lib/concept-hierarchy";

function node(id, name, parentId, attrs = {}) {
  return {
    id,
    name,
    parent_id: parentId,
    status: "active",
    aliases: [],
    topics_count: 0,
    usage_count: 0,
    usage_inversion: false,
    ...attrs,
  };
}

const CHAIN = [
  node(1, "Hosting", null, { topics_count: 10 }),
  node(2, "Docker", 1, { topics_count: 5 }),
  node(3, "Compose", 2, { topics_count: 3 }),
  node(4, "Networking", 3, { topics_count: 2 }),
  node(5, "NGINX", 4, {
    topics_count: 40,
    usage_count: 40,
    usage_inversion: true,
  }),
  node(6, "Backups", 1, { topics_count: 4, status: "candidate" }),
  node(7, "Email", null, { topics_count: 7, aliases: ["smtp"] }),
];

module("Unit | Lib | concept-hierarchy", function (hooks) {
  setupTest(hooks);

  test("buildConceptForest annotates depth, lineage, and subtree totals", function (assert) {
    const { roots, byId } = buildConceptForest(CHAIN);

    assert.deepEqual(
      roots.map((root) => root.name),
      ["Hosting", "Email"],
      "sorts the largest tree first"
    );
    assert.strictEqual(byId.get(5).level, 5, "computes the one-based level");
    assert.deepEqual(
      byId.get(3).ancestors.map((ancestor) => ancestor.name),
      ["Hosting", "Docker"],
      "lists ancestors from the root down"
    );
    assert.strictEqual(
      byId.get(1).descendantCount,
      5,
      "counts every descendant"
    );
    assert.strictEqual(
      byId.get(1).totalTopics,
      64,
      "adds up topics across the branch"
    );
    assert.true(byId.get(7).isStandalone, "flags childless roots");
    assert.true(
      byId.get(2).isSingleChildLink,
      "flags a level with one child that carries the rest of the branch"
    );
    assert.false(
      byId.get(4).isSingleChildLink,
      "does not flag the parent of a leaf"
    );
  });

  test("buildConceptForest flags concepts nested deeper than the limit", function (assert) {
    const defaults = buildConceptForest(CHAIN);
    assert.true(defaults.byId.get(5).isDeep, "level 5 is too deep by default");
    assert.false(defaults.byId.get(4).isDeep, "level 4 is allowed by default");
    assert.true(
      defaults.byId.get(1).hasDeepDescendants,
      "marks the tree that contains the deep concept"
    );

    const strict = buildConceptForest(CHAIN, { maxDepth: 1 });
    assert.true(strict.byId.get(3).isDeep, "honours a custom limit");
  });

  test("buildConceptForest reports usage inversions flagged by the server", function (assert) {
    const { byId, stats } = buildConceptForest(CHAIN);

    assert.true(byId.get(5).isInversion, "keeps the server flag");
    assert.strictEqual(
      byId.get(5).inversionRatio,
      40,
      "computes the ratio against the parent's usage"
    );
    assert.strictEqual(stats.inversionCount, 1, "counts inversions");
  });

  test("buildConceptForest computes summary stats", function (assert) {
    const { stats } = buildConceptForest(CHAIN);

    assert.strictEqual(stats.total, 7, "counts concepts");
    assert.strictEqual(stats.candidateCount, 1, "counts candidates");
    assert.strictEqual(stats.treeCount, 1, "counts roots with children");
    assert.strictEqual(stats.standaloneCount, 1, "counts childless roots");
    assert.strictEqual(stats.deepestLevel, 5, "finds the deepest level");
    assert.strictEqual(stats.deepCount, 1, "counts concepts nested too deep");
    assert.deepEqual(
      stats.levels.map((level) => level.count),
      [2, 2, 1, 1, 1],
      "counts concepts per level"
    );
    assert.deepEqual(
      stats.levels.map((level) => level.isDeep),
      [false, false, false, false, true],
      "marks the levels beyond the limit"
    );
  });

  test("buildConceptForest survives orphans and cycles", function (assert) {
    const { roots, allNodes } = buildConceptForest([
      node(1, "A", 2),
      node(2, "B", 1),
      node(3, "Orphan", 99),
    ]);

    assert.strictEqual(allNodes.length, 3, "keeps every concept");
    assert.deepEqual(
      roots.map((root) => root.name).sort(),
      ["B", "Orphan"],
      "breaks the cycle and treats a missing parent as top level"
    );
  });

  test("layoutDepthMap gives every leaf a row and each parent the rows of its children", function (assert) {
    const { roots, byId } = buildConceptForest(CHAIN);
    const { columns, rows } = layoutDepthMap(roots);
    const cellFor = (id) =>
      columns
        .flatMap((column) => column.cells)
        .find((cell) => cell.node === byId.get(id));

    assert.strictEqual(columns.length, 5, "renders one column per level");
    assert.true(columns[4].isDeep, "marks columns beyond the limit");
    assert.strictEqual(rows, 2, "the map is as tall as its leaves");
    assert.strictEqual(cellFor(5).rows, 1, "a leaf takes one row");
    assert.strictEqual(
      cellFor(1).rows,
      cellFor(2).rows + cellFor(6).rows,
      "a parent spans its children"
    );
    assert.strictEqual(
      cellFor(6).top,
      cellFor(2).rows,
      "siblings stack without overlapping"
    );
    assert.strictEqual(cellFor(7), undefined, "leaves standalone roots out");
  });

  test("layoutDepthMap sizes leaves by topics when asked", function (assert) {
    const { roots, byId } = buildConceptForest(CHAIN);
    const { columns } = layoutDepthMap(roots, { metric: "topics" });
    const rowsFor = (id) =>
      columns
        .flatMap((column) => column.cells)
        .find((cell) => cell.node === byId.get(id)).rows;

    assert.strictEqual(rowsFor(5), 8, "the busiest leaf is the tallest");
    assert.strictEqual(
      rowsFor(6),
      1.7,
      "other leaves scale with their topics above the one-row minimum"
    );
  });

  test("layoutDepthMap narrows large taxonomies to the deep trees", function (assert) {
    const shallow = Array.from({ length: 25 }, (_, index) => [
      node(100 + index, `Root ${index}`, null),
      node(200 + index, `Child ${index}`, 100 + index),
    ]).flat();
    const { roots } = buildConceptForest([...CHAIN, ...shallow]);

    const auto = layoutDepthMap(roots);
    assert.strictEqual(auto.scope, "deep", "defaults to the deep trees");
    assert.strictEqual(auto.columns[0].cells.length, 1, "shows only that tree");
    assert.strictEqual(auto.hiddenTreeCount, 25, "reports the hidden trees");

    const top = layoutDepthMap(roots, { scope: "top" });
    assert.strictEqual(
      top.columns[0].cells.length,
      12,
      "limits the largest trees"
    );

    const all = layoutDepthMap(roots, { scope: "all" });
    assert.strictEqual(all.hiddenTreeCount, 0, "can show every tree");
  });

  test("layoutDepthMap can focus on one branch", function (assert) {
    const { roots, byId } = buildConceptForest(CHAIN);
    const { columns, rows } = layoutDepthMap(roots, {
      focusNode: byId.get(3),
    });

    assert.deepEqual(
      columns.map((column) => column.level),
      [3, 4, 5],
      "starts at the focused concept's level"
    );
    assert.strictEqual(
      columns[0].cells[0].rows,
      rows,
      "the focused concept fills the map"
    );
  });
});
