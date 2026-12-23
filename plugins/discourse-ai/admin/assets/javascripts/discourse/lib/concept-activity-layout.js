// Hierarchical squarified treemap layout for the concept activity report.
// Concepts are sized by the selected metric; parents with enough room render
// as framed group containers holding their nested children.

const OUTER_GAP = 4;
const INNER_GAP = 3;
const GROUP_HEADER_HEIGHT = 26;
const GROUP_PADDING = 4;
const MIN_GROUP_WIDTH = 132;
const MIN_GROUP_HEIGHT = 86;

function worstAspectRatio(row, shortSide) {
  if (!row.length || shortSide <= 0) {
    return Infinity;
  }

  let sum = 0;
  let min = Infinity;
  let max = -Infinity;
  for (const item of row) {
    sum += item.area;
    if (item.area < min) {
      min = item.area;
    }
    if (item.area > max) {
      max = item.area;
    }
  }

  if (sum <= 0 || min <= 0) {
    return Infinity;
  }

  const s2 = shortSide * shortSide;
  const sum2 = sum * sum;
  return Math.max((s2 * max) / sum2, sum2 / (s2 * min));
}

function layoutStrip(row, rect, out) {
  const sum = row.reduce((acc, item) => acc + item.area, 0);
  if (sum <= 0) {
    return rect;
  }

  if (rect.w >= rect.h) {
    const stripW = rect.h > 0 ? Math.min(rect.w, sum / rect.h) : 0;
    let cursorY = rect.y;
    for (const item of row) {
      const itemH = stripW > 0 ? item.area / stripW : 0;
      out.push({
        item: item.data,
        x: rect.x,
        y: cursorY,
        w: stripW,
        h: itemH,
      });
      cursorY += itemH;
    }
    return {
      x: rect.x + stripW,
      y: rect.y,
      w: Math.max(0, rect.w - stripW),
      h: rect.h,
    };
  }

  const stripH = rect.w > 0 ? Math.min(rect.h, sum / rect.w) : 0;
  let cursorX = rect.x;
  for (const item of row) {
    const itemW = stripH > 0 ? item.area / stripH : 0;
    out.push({
      item: item.data,
      x: cursorX,
      y: rect.y,
      w: itemW,
      h: stripH,
    });
    cursorX += itemW;
  }
  return {
    x: rect.x,
    y: rect.y + stripH,
    w: rect.w,
    h: Math.max(0, rect.h - stripH),
  };
}

function squarify(items, rect) {
  const positive = items
    .filter((item) => item.value > 0)
    .sort((a, b) => b.value - a.value);

  if (!positive.length || rect.w <= 0 || rect.h <= 0) {
    return [];
  }

  const totalWeight = positive.reduce((sum, item) => sum + item.value, 0);
  const totalArea = rect.w * rect.h;
  const scaled = positive.map((data) => ({
    data,
    area: (data.value / totalWeight) * totalArea,
  }));

  const placed = [];
  let remaining = scaled;
  let curRect = { ...rect };

  while (remaining.length) {
    const shortSide = Math.min(curRect.w, curRect.h);
    if (shortSide <= 0) {
      break;
    }

    const row = [remaining[0]];
    let bestWorst = worstAspectRatio(row, shortSide);
    let idx = 1;

    while (idx < remaining.length) {
      const next = remaining[idx];
      row.push(next);
      const nextWorst = worstAspectRatio(row, shortSide);
      if (nextWorst <= bestWorst) {
        bestWorst = nextWorst;
        idx++;
      } else {
        row.pop();
        break;
      }
    }

    curRect = layoutStrip(row, curRect, placed);
    remaining = remaining.slice(idx);
  }

  return placed;
}

function countDescendants(node) {
  let count = 0;
  for (const child of node.children) {
    count += 1 + countDescendants(child);
  }
  node.descendantCount = count;
  return count;
}

function insetRect(rect, gap) {
  const half = gap / 2;
  return {
    x: rect.x + half,
    y: rect.y + half,
    w: Math.max(1, rect.w - gap),
    h: Math.max(1, rect.h - gap),
  };
}

/**
 * @param {Array} concepts rows from the activity endpoint
 * @param {Array} neighbors [{a, b, similarity}]
 * @param {"views"|"posts"} metric
 * @param {{width?: number, height?: number, focusId?: number|null, maxVisualDepth?: number}|number} [options]
 * @returns {{nodes: Array, links: Array, width: number, height: number, focusNode: Object|null}}
 */
export function buildActivityLayout(concepts, neighbors, metric, options = {}) {
  const opts =
    typeof options === "number"
      ? { width: Math.round(500 * options), height: 500 }
      : options;
  const width = Math.max(1, opts.width ?? 800);
  const height = Math.max(1, opts.height ?? 500);
  const focusId = opts.focusId ?? null;
  const maxVisualDepth = opts.maxVisualDepth ?? 2;

  const byId = new Map(
    concepts
      .filter((c) => c[metric] > 0)
      .map((c) => [c.id, { ...c, value: c[metric], children: [] }])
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
      width,
      height,
      focusNode: null,
    };
  }

  roots.forEach(countDescendants);

  const requestedFocus = focusId ? byId.get(focusId) : null;
  const focusNode = requestedFocus?.children.length ? requestedFocus : null;
  const topItems = focusNode ? focusNode.children : roots;

  const nodes = [];
  const layoutLevel = (items, rect, depth) => {
    const gap = depth === 0 ? OUTER_GAP : INNER_GAP;
    for (const entry of squarify(items, rect)) {
      const box = insetRect(entry, gap);
      const { children, ...fields } = entry.item;
      const isGroup =
        children.length > 0 &&
        depth < maxVisualDepth &&
        box.w >= MIN_GROUP_WIDTH &&
        box.h >= MIN_GROUP_HEIGHT;

      nodes.push({
        ...fields,
        depth,
        x: box.x,
        y: box.y,
        w: box.w,
        h: box.h,
        cx: box.x + box.w / 2,
        cy: box.y + box.h / 2,
        isGroup,
        hasChildren: children.length > 0,
        childCount: children.length,
      });

      if (isGroup) {
        layoutLevel(
          children,
          {
            x: box.x + GROUP_PADDING,
            y: box.y + GROUP_HEADER_HEIGHT,
            w: Math.max(0, box.w - GROUP_PADDING * 2),
            h: Math.max(0, box.h - GROUP_HEADER_HEIGHT - GROUP_PADDING),
          },
          depth + 1
        );
      }
    }
  };

  layoutLevel(topItems, { x: 0, y: 0, w: width, h: height }, 0);

  const links = (neighbors || []).filter((n) => byId.has(n.a) && byId.has(n.b));

  return {
    nodes,
    links,
    width,
    height,
    focusNode: focusNode ? { ...focusNode, children: undefined } : null,
  };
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
    return [{ key: "unclassified", share: 1 }];
  }
  return parts
    .filter((p) => p.value > 0)
    .map((p) => ({
      key: p.key,
      share: p.value / total,
    }));
}

// -1 (all negative) .. 1 (all positive), over classified posts.
export function netSentiment(concept) {
  if (!concept.classified) {
    return 0;
  }
  return (concept.positive - concept.negative) / concept.classified;
}
