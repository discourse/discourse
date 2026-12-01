import { ajax } from "discourse/lib/ajax";

const DEFAULT_MAX_DEPTH = 3;
const MAX_LEAF_ROWS = 8;
const TOP_TREES_LIMIT = 12;
const SCOPE_THRESHOLD = 20;

export function reparentConcept(conceptId, parentId) {
  return ajax(`/admin/plugins/discourse-ai/ai-concepts/${conceptId}.json`, {
    type: "PUT",
    contentType: "application/json",
    data: JSON.stringify({ ai_concept: { parent_id: parentId } }),
  });
}

/**
 * Links flat concept rows into trees and annotates each node with its depth,
 * lineage, and subtree totals.
 *
 * @param {Object[]} rawNodes Rows from the tree endpoint.
 * @param {Object} [options]
 * @param {number} [options.maxDepth] Deepest zero-based depth automatic curation allows.
 */
export function buildConceptForest(
  rawNodes = [],
  { maxDepth = DEFAULT_MAX_DEPTH } = {}
) {
  const byId = new Map();

  for (const raw of rawNodes) {
    byId.set(raw.id, {
      ...raw,
      aliases: raw.aliases || [],
      topics_count: raw.topics_count || 0,
      usage_count: raw.usage_count || 0,
      children: [],
      parentNode: null,
    });
  }

  const roots = [];

  for (const node of byId.values()) {
    const parent = byId.get(node.parent_id);

    if (parent && !closesCycle(node, parent)) {
      node.parentNode = parent;
      parent.children.push(node);
    } else {
      roots.push(node);
    }
  }

  for (const root of roots) {
    annotate(root, [], maxDepth);
  }
  roots.sort(compareNodes);

  const allNodes = Array.from(byId.values());

  return {
    roots,
    byId,
    allNodes,
    stats: computeStats(allNodes, roots, maxDepth),
  };
}

function closesCycle(node, candidateParent) {
  let current = candidateParent;

  while (current) {
    if (current === node) {
      return true;
    }
    current = current.parentNode;
  }

  return false;
}

function annotate(node, ancestors, maxDepth) {
  node.ancestors = ancestors;
  node.depth = ancestors.length;
  node.level = node.depth + 1;
  node.isDeep = node.depth > maxDepth;
  node.isInversion = Boolean(node.parentNode && node.usage_inversion);
  node.inversionRatio = node.isInversion
    ? Math.round(
        (node.usage_count / Math.max(1, node.parentNode.usage_count)) * 10
      ) / 10
    : null;

  node.descendantCount = 0;
  node.totalTopics = node.topics_count;
  node.deepestLevel = node.level;

  const lineage = [...ancestors, node];
  for (const child of node.children) {
    annotate(child, lineage, maxDepth);
    node.descendantCount += 1 + child.descendantCount;
    node.totalTopics += child.totalTopics;
    node.deepestLevel = Math.max(node.deepestLevel, child.deepestLevel);
  }

  node.hasDeepDescendants = node.deepestLevel > maxDepth + 1;
  node.isStandalone = node.depth === 0 && node.children.length === 0;
  node.isSingleChildLink =
    node.children.length === 1 && node.descendantCount > 1;
  node.children.sort(compareNodes);
}

function compareNodes(a, b) {
  return (
    b.descendantCount - a.descendantCount ||
    b.totalTopics - a.totalTopics ||
    a.name.localeCompare(b.name)
  );
}

function computeStats(allNodes, roots, maxDepth) {
  const levelCounts = [];
  let levelSum = 0;

  for (const node of allNodes) {
    levelCounts[node.depth] = (levelCounts[node.depth] || 0) + 1;
    levelSum += node.level;
  }

  const largestLevel = Math.max(1, ...levelCounts.filter(Boolean));
  const trees = roots.filter((root) => !root.isStandalone);
  const count = (predicate) => allNodes.filter(predicate).length;

  return {
    total: allNodes.length,
    activeCount: count((node) => node.status === "active"),
    candidateCount: count((node) => node.status === "candidate"),
    treeCount: trees.length,
    deepTreeCount: trees.filter((root) => root.hasDeepDescendants).length,
    standaloneCount: roots.length - trees.length,
    deepestLevel: levelCounts.length,
    averageLevel: allNodes.length
      ? Math.round((levelSum / allNodes.length) * 10) / 10
      : 0,
    deepCount: count((node) => node.isDeep),
    inversionCount: count((node) => node.isInversion),
    singleChildLinkCount: count((node) => node.isSingleChildLink),
    levels: Array.from(levelCounts, (levelCount, depth) => ({
      depth,
      level: depth + 1,
      count: levelCount || 0,
      percent: Math.round(((levelCount || 0) / largestLevel) * 100),
      isDeep: depth > maxDepth,
    })),
  };
}

export function matchesConceptFilter(node, query) {
  return (
    node.name.toLowerCase().includes(query) ||
    node.aliases.some((alias) => alias.toLowerCase().includes(query))
  );
}

/**
 * Lays trees out as one column per level, measured in rows. A leaf is one row
 * tall, or up to eight when sized by topics, and a parent spans exactly its
 * children.
 *
 * @param {Object[]} roots Annotated roots from `buildConceptForest`.
 * @param {Object} [options]
 * @param {"concepts"|"topics"} [options.metric] What a leaf weighs.
 * @param {"auto"|"deep"|"top"|"all"} [options.scope] Which trees to include.
 * @param {Object} [options.focusNode] Restrict the map to this node's subtree.
 */
export function layoutDepthMap(
  roots,
  { metric = "concepts", scope = "auto", focusNode = null } = {}
) {
  const trees = roots.filter((root) => !root.isStandalone);
  const deepTrees = trees.filter((root) => root.hasDeepDescendants);

  let resolvedScope = scope;
  if (resolvedScope === "auto") {
    if (trees.length <= SCOPE_THRESHOLD) {
      resolvedScope = "all";
    } else {
      resolvedScope = deepTrees.length ? "deep" : "top";
    }
  }
  if (resolvedScope === "deep" && !deepTrees.length) {
    resolvedScope = "all";
  }

  let shownRoots = trees;
  if (focusNode) {
    shownRoots = [focusNode];
  } else if (resolvedScope === "deep") {
    shownRoots = deepTrees;
  } else if (resolvedScope === "top") {
    shownRoots = trees.slice(0, TOP_TREES_LIMIT);
  }

  const hiddenTrees = focusNode
    ? []
    : trees.filter((root) => !shownRoots.includes(root));

  let largestLeaf = 1;
  const measure = (node) => {
    if (node.children.length) {
      node.children.forEach(measure);
    } else {
      largestLeaf = Math.max(largestLeaf, node.topics_count);
    }
  };
  if (metric === "topics") {
    shownRoots.forEach(measure);
  }

  const baseDepth = focusNode ? focusNode.depth : 0;
  const columns = [];

  // Every leaf gets at least one row so no concept is too small to read.
  const place = (node, top) => {
    let rows = 0;
    for (const child of node.children) {
      rows += place(child, top + rows);
    }
    if (!node.children.length) {
      rows =
        metric === "topics"
          ? 1 + ((MAX_LEAF_ROWS - 1) * node.topics_count) / largestLeaf
          : 1;
    }

    const index = node.depth - baseDepth;
    columns[index] ??= { level: node.level, isDeep: node.isDeep, cells: [] };
    columns[index].cells.push({ node, top, rows });

    return rows;
  };

  let rows = 0;
  for (const root of shownRoots) {
    rows += place(root, rows);
  }

  for (const column of columns) {
    column.cells.sort((first, second) => first.top - second.top);
  }

  return {
    columns,
    rows,
    scope: resolvedScope,
    hiddenTreeCount: hiddenTrees.length,
    hiddenConceptCount: hiddenTrees.reduce(
      (sum, root) => sum + 1 + root.descendantCount,
      0
    ),
  };
}
