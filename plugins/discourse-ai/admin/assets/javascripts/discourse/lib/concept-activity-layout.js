// Layout for the concept activity map: concepts are circles sized by the
// selected metric, children are packed inside their parent, and top-level
// clusters are placed next to the clusters they have neighbour links with.

const PADDING = 4;
const TOP_LEVEL_GAP = 18;
const MIN_RADIUS = 6;

function overlaps(x, y, r, placed, gap) {
  return placed.some((p) => Math.hypot(p.x - x, p.y - y) < p.r + r + gap);
}

// Places a circle on growing rings around an anchor, picking the free spot
// closest to the origin (x distances shrunk by `aspect` to favour wide layouts).
function place(circle, placed, gap, anchor = { x: 0, y: 0, r: 0 }, aspect = 1) {
  if (placed.length === 0) {
    circle.x = 0;
    circle.y = 0;
    placed.push(circle);
    return;
  }

  const start = anchor.r + circle.r + gap;
  for (let distance = start; ; distance += Math.max(2, circle.r / 4)) {
    const steps = Math.max(12, Math.ceil((2 * Math.PI * distance) / 8));
    let best = null;
    for (let i = 0; i < steps; i++) {
      const angle = (i / steps) * 2 * Math.PI;
      const x = anchor.x + Math.cos(angle) * distance;
      const y = anchor.y + Math.sin(angle) * distance;
      if (!overlaps(x, y, circle.r, placed, gap)) {
        const cost = Math.hypot(x / aspect, y);
        if (!best || cost < best.cost) {
          best = { x, y, cost };
        }
      }
    }
    if (best) {
      circle.x = best.x;
      circle.y = best.y;
      placed.push(circle);
      return;
    }
  }
}

function enclose(circles) {
  const minX = Math.min(...circles.map((c) => c.x - c.r));
  const maxX = Math.max(...circles.map((c) => c.x + c.r));
  const minY = Math.min(...circles.map((c) => c.y - c.r));
  const maxY = Math.max(...circles.map((c) => c.y + c.r));
  const cx = (minX + maxX) / 2;
  const cy = (minY + maxY) / 2;
  const r = Math.max(
    ...circles.map((c) => Math.hypot(c.x - cx, c.y - cy) + c.r)
  );
  return { cx, cy, r };
}

// Recursively sizes a node: leaves by value, parents by their packed children.
function pack(node, scale) {
  const ownRadius = Math.max(MIN_RADIUS, Math.sqrt(node.value) * scale);
  if (!node.children.length) {
    node.r = ownRadius;
    return node;
  }

  const placed = [];
  node.children
    .map((child) => pack(child, scale))
    .sort((a, b) => b.r - a.r)
    .forEach((child) => {
      const before = { x: child.x, y: child.y };
      place(child, placed, PADDING);
      shiftChildren(child, child.x - before.x, child.y - before.y);
    });

  const { cx, cy, r } = enclose(placed);
  placed.forEach((child) => shift(child, -cx, -cy));
  node.r = Math.max(ownRadius, r + PADDING * 2);
  return node;
}

function shift(node, dx, dy) {
  node.x += dx;
  node.y += dy;
  node.children.forEach((child) => shift(child, dx, dy));
}

function flatten(node, depth, out) {
  out.push({ ...node, depth, children: undefined });
  node.children.forEach((child) => flatten(child, depth + 1, out));
  return out;
}

/**
 * @param {Array} concepts rows from the activity endpoint
 * @param {Array} neighbors [{a, b, similarity}]
 * @param {"views"|"posts"} metric
 * @returns {{nodes: Array, links: Array, bounds: {x, y, width, height}}}
 */
export function buildActivityLayout(concepts, neighbors, metric, aspect = 1.6) {
  const byId = new Map(
    concepts
      .filter((c) => c[metric] > 0)
      .map((c) => [c.id, { ...c, value: c[metric], children: [], x: 0, y: 0 }])
  );

  const roots = [];
  for (const node of byId.values()) {
    const parent = byId.get(node.parent_id);
    (parent ? parent.children : roots).push(node);
  }

  if (!roots.length) {
    return {
      nodes: [],
      links: [],
      bounds: { x: 0, y: 0, width: 0, height: 0 },
    };
  }

  const maxValue = Math.max(...roots.map((r) => r.value));
  const scale = 60 / Math.sqrt(maxValue);
  roots.forEach((root) => pack(root, scale));

  // Map every concept to its top-level ancestor to place linked clusters together.
  const rootOf = new Map();
  const mark = (node, root) => {
    rootOf.set(node.id, root);
    node.children.forEach((child) => mark(child, root));
  };
  roots.forEach((root) => mark(root, root));

  const links = neighbors.filter((n) => byId.has(n.a) && byId.has(n.b));
  const linkCount = (a, b) =>
    links.filter(
      (l) =>
        (rootOf.get(l.a) === a && rootOf.get(l.b) === b) ||
        (rootOf.get(l.a) === b && rootOf.get(l.b) === a)
    ).length;

  const placed = [];
  [...roots]
    .sort((a, b) => b.r - a.r)
    .forEach((root) => {
      const target = { x: root.x, y: root.y };
      const anchor = placed
        .map((p) => ({ p, n: linkCount(p, root) }))
        .filter(({ n }) => n > 0)
        .sort((a, b) => b.n - a.n)[0]?.p;
      place(root, placed, TOP_LEVEL_GAP, anchor, aspect);
      shiftChildren(root, root.x - target.x, root.y - target.y);
    });

  const nodes = roots.flatMap((root) => flatten(root, 0, []));
  const minX = Math.min(...nodes.map((n) => n.x - n.r));
  const maxX = Math.max(...nodes.map((n) => n.x + n.r));
  const minY = Math.min(...nodes.map((n) => n.y - n.r)) - 20;
  const maxY = Math.max(...nodes.map((n) => n.y + n.r));

  return {
    nodes,
    links,
    bounds: { x: minX, y: minY, width: maxX - minX, height: maxY - minY },
  };
}

function shiftChildren(node, dx, dy) {
  node.children.forEach((child) => shift(child, dx, dy));
}

// SVG path for a ring segment between two angles (radians, 0 = 12 o'clock).
export function ringSegment(inner, outer, start, end) {
  const sweep = end - start;
  if (sweep >= 2 * Math.PI - 1e-6) {
    end = start + 2 * Math.PI - 1e-4;
  }
  const point = (r, a) => [r * Math.sin(a), -r * Math.cos(a)];
  const large = end - start > Math.PI ? 1 : 0;
  const [x0, y0] = point(outer, start);
  const [x1, y1] = point(outer, end);
  const [x2, y2] = point(inner, end);
  const [x3, y3] = point(inner, start);
  const f = (n) => n.toFixed(2);
  return `M${f(x0)},${f(y0)}A${outer},${outer} 0 ${large} 1 ${f(x1)},${f(y1)}L${f(x2)},${f(y2)}A${inner},${inner} 0 ${large} 0 ${f(x3)},${f(y3)}Z`;
}

// Negative / neutral / positive / unclassified shares of a concept's posts.
export function sentimentSegments(concept) {
  const unclassified = Math.max(0, concept.posts - concept.classified);
  const neutral = Math.max(
    0,
    concept.classified - concept.positive - concept.negative
  );
  const parts = [
    { key: "negative", value: concept.negative },
    { key: "neutral", value: neutral },
    { key: "positive", value: concept.positive },
    { key: "unclassified", value: unclassified },
  ];
  const total = parts.reduce((sum, p) => sum + p.value, 0);
  if (!total) {
    return [{ key: "unclassified", start: 0, end: 2 * Math.PI, share: 1 }];
  }
  let angle = 0;
  return parts
    .filter((p) => p.value > 0)
    .map((p) => {
      const start = angle;
      angle += (p.value / total) * 2 * Math.PI;
      return { key: p.key, start, end: angle, share: p.value / total };
    });
}

// -1 (all negative) .. 1 (all positive), over classified posts.
export function netSentiment(concept) {
  if (!concept.classified) {
    return 0;
  }
  return (concept.positive - concept.negative) / concept.classified;
}
