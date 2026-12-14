const MAX_VISUAL_DEPTH = 5;
const TRACK_PADDING_X = 8;
const TRACK_PADDING_Y = 8;
const INDICATOR_GUTTER = 12;
const INDENT_STEP_PX = 9;
const ROOT_BAR_HEIGHT = 5;
const CHILD_BAR_HEIGHT = 3.5;
const COLLAPSED_BAR_HEIGHT = 3;
const ROW_GAP_PX = 3;
const ROOT_GAP_PX = 7;

const excerptCache = new WeakMap();

export function estimateMinimapPostHeight(post) {
  const cookedLen = post?.cooked?.length || 0;
  return 140 + Math.min(450, Math.round(cookedLen * 0.22));
}

/**
 * Extracts a clean plain-text excerpt for a post, stripping leading blockquotes
 * so hover previews show the commenter's own words.
 */
export function extractPostExcerpt(post, maxLength = 120) {
  if (!post) {
    return "";
  }

  if (post.deleted_post_placeholder) {
    return "";
  }

  const cached = excerptCache.get(post);
  if (cached !== undefined) {
    return cached;
  }

  const rawHtml = post.cooked || "";
  if (!rawHtml) {
    excerptCache.set(post, "");
    return "";
  }

  const container = document.createElement("div");
  container.innerHTML = rawHtml;

  // Strip Discourse quote blocks so previews don't repeat the parent comment.
  for (const quote of container.querySelectorAll("aside.quote, blockquote")) {
    quote.remove();
  }

  let text = (container.textContent || "").replace(/\s+/g, " ").trim();

  // Fallback if the post consisted entirely of a quote.
  if (!text) {
    container.innerHTML = rawHtml;
    text = (container.textContent || "").replace(/\s+/g, " ").trim();
  }

  if (text.length > maxLength) {
    text = `${text.slice(0, maxLength - 1).trimEnd()}…`;
  }

  excerptCache.set(post, text);
  return text;
}

function computeBarWidth(post, availableWidth, isRoot, isCollapsed) {
  const minWidth = Math.max(18, Math.round(availableWidth * 0.34));
  if (isCollapsed) {
    return Math.round(availableWidth * 0.52);
  }

  const len = post?.cooked?.length || 0;
  // Logarithmic curve: short 40-char replies ~48%, long 1500-char essays ~96%.
  const ratio = Math.min(1, Math.log1p(len) / Math.log1p(1800));
  const baseMin = isRoot ? 0.5 : 0.38;
  const scaled = availableWidth * (baseMin + (0.98 - baseMin) * ratio);
  return Math.max(minWidth, Math.min(availableWidth, Math.round(scaled)));
}

/**
 * Builds the 2D structural silhouette for the nested replies tree minimap.
 * Pure, deterministic, and cycle-safe.
 */
export function buildMinimapLayout({
  rootNodes = [],
  topic = null,
  expansionState = null,
  fetchedChildrenCache = null,
  collapseFromDepth = null,
  pinnedPostIds = [],
  currentUserId = null,
  maxDepth = null,
  trackWidth = 144,
} = {}) {
  const items = [];
  const rootBands = [];
  const postNumberToIndex = new Map();
  const pinnedSet = new Set(pinnedPostIds || []);
  const opUserId = topic?.user_id ?? null;
  const topicId = topic?.id ?? null;

  let y = TRACK_PADDING_Y;
  let totalWeight = 0;
  let hasOP = false;
  let hasPinned = false;
  let hasUnread = false;

  const usableRight = Math.max(
    TRACK_PADDING_X + 36,
    trackWidth - TRACK_PADDING_X - INDICATOR_GUTTER
  );

  const resolveChildren = (node) => {
    const postNumber = node?.post?.post_number;
    if (topicId != null && postNumber != null && fetchedChildrenCache) {
      const cached = fetchedChildrenCache.get(`${topicId}:${postNumber}`);
      if (cached?.childNodes) {
        return cached.childNodes;
      }
    }
    return node?.children || [];
  };

  const countVisibleDescendants = (nodes, depth, seen) => {
    let count = 0;
    for (const child of nodes || []) {
      const post = child?.post;
      if (!post || seen.has(post.post_number)) {
        continue;
      }
      seen.add(post.post_number);
      count++;
      const state = expansionState?.get(post.post_number);
      const collapsed = Boolean(state?.collapsed);
      const atCap = maxDepth != null && depth >= maxDepth;
      const expanded =
        !collapsed &&
        !atCap &&
        (state !== undefined
          ? state.expanded
          : collapseFromDepth == null || depth < collapseFromDepth);
      if (expanded) {
        count += countVisibleDescendants(
          resolveChildren(child),
          depth + 1,
          seen
        );
      }
    }
    return count;
  };

  const walk = (node, depth, rootCtx) => {
    const post = node?.post;
    if (!post || rootCtx.seen.has(post.post_number)) {
      return;
    }
    rootCtx.seen.add(post.post_number);

    const postNumber = post.post_number;
    const state = expansionState?.get(postNumber);
    const isCollapsed = Boolean(state?.collapsed);
    const atCap = maxDepth != null && depth >= maxDepth;
    const children = resolveChildren(node);
    const defaultExpanded =
      (children.length > 0 ||
        post.deleted_post_placeholder === true ||
        post.ignored_post_placeholder === true) &&
      (collapseFromDepth == null || depth < collapseFromDepth);
    const isExpanded =
      !isCollapsed &&
      !atCap &&
      (state !== undefined ? state.expanded : defaultExpanded);

    const isRoot = depth === 0;
    const visualDepth = Math.min(depth, MAX_VISUAL_DEPTH);
    const x = TRACK_PADDING_X + visualDepth * INDENT_STEP_PX;
    const availableWidth = Math.max(20, usableRight - x);
    const height = isCollapsed
      ? COLLAPSED_BAR_HEIGHT
      : isRoot
        ? ROOT_BAR_HEIGHT
        : CHILD_BAR_HEIGHT;
    const width = computeBarWidth(post, availableWidth, isRoot, isCollapsed);

    const totalDescendants =
      post.total_descendant_count || post.direct_reply_count || 0;
    const visibleDescendants = isExpanded
      ? countVisibleDescendants(children, depth + 1, new Set(rootCtx.seen))
      : 0;
    const hiddenReplies = Math.max(0, totalDescendants - visibleDescendants);

    const isPinned = isRoot && pinnedSet.has(post.id);
    const isOP =
      opUserId != null &&
      post.user_id === opUserId &&
      !post.deleted_post_placeholder;
    const isCurrentUser =
      currentUserId != null &&
      post.user_id === currentUserId &&
      !post.deleted_post_placeholder;
    const isUnread =
      currentUserId != null &&
      post.read === false &&
      !post.deleted_post_placeholder;

    if (isOP) {
      hasOP = true;
    }
    if (isPinned) {
      hasPinned = true;
    }
    if (isUnread) {
      hasUnread = true;
    }

    const estimatedDocHeight = isCollapsed
      ? 48
      : estimateMinimapPostHeight(post);

    const item = {
      index: items.length,
      post,
      postNumber,
      postId: post.id,
      rootIndex: rootCtx.rootIndex,
      rootPostNumber: rootCtx.rootPostNumber,
      rootUsername: rootCtx.rootUsername,
      depth,
      visualDepth,
      isRoot,
      isPinned,
      isOP,
      isCurrentUser,
      isUnread,
      isCollapsed,
      isDeleted: Boolean(post.deleted_post_placeholder),
      hiddenReplies,
      totalDescendants,
      likeCount: post.like_count || 0,
      x,
      y,
      width,
      height,
      centerY: y + height / 2,
      estimatedDocHeight,
      cumWeightStart: totalWeight,
      cumWeightEnd: totalWeight + estimatedDocHeight,
    };

    postNumberToIndex.set(postNumber, items.length);
    items.push(item);
    totalWeight += estimatedDocHeight;
    y += height + ROW_GAP_PX;

    if (isExpanded && children.length > 0) {
      for (const child of children) {
        walk(child, depth + 1, rootCtx);
      }
    }
  };

  for (let rootIndex = 0; rootIndex < rootNodes.length; rootIndex++) {
    const rootNode = rootNodes[rootIndex];
    if (!rootNode?.post) {
      continue;
    }

    if (items.length > 0) {
      y += ROOT_GAP_PX - ROW_GAP_PX;
    }

    const bandStartIndex = items.length;
    const bandYStart = y;
    const rootPostNumber = rootNode.post.post_number;
    const rootUsername = rootNode.post.username || "";

    walk(rootNode, 0, {
      rootIndex,
      rootPostNumber,
      rootUsername,
      seen: new Set(),
    });

    const bandEndIndex = items.length - 1;
    if (bandEndIndex >= bandStartIndex) {
      const lastItem = items[bandEndIndex];
      const yStart = bandYStart - 2;
      const yEnd = lastItem.y + lastItem.height + 2;
      rootBands.push({
        rootIndex,
        rootPostNumber,
        startIndex: bandStartIndex,
        endIndex: bandEndIndex,
        yStart,
        yEnd,
        bandHeight: Math.max(0, yEnd - yStart),
        spineX: TRACK_PADDING_X + 2,
        spineYStart: bandYStart + ROOT_BAR_HEIGHT,
        spineYEnd: lastItem.y + lastItem.height / 2,
        hasChildren: bandEndIndex > bandStartIndex,
      });
    }
  }

  // Normalize cumulative document weights to 0..1 for smooth scrubbing fallback.
  if (totalWeight > 0) {
    for (const item of items) {
      item.normStart = item.cumWeightStart / totalWeight;
      item.normEnd = item.cumWeightEnd / totalWeight;
    }
  }

  const contentHeight = Math.max(
    TRACK_PADDING_Y * 2,
    items.length > 0
      ? items[items.length - 1].y +
          items[items.length - 1].height +
          TRACK_PADDING_Y
      : TRACK_PADDING_Y * 2
  );

  return {
    items,
    rootBands,
    postNumberToIndex,
    contentHeight,
    totalWeight,
    rootCount: rootBands.length,
    trackWidth,
    indicatorX: trackWidth - TRACK_PADDING_X - 3,
    hasOP,
    hasPinned,
    hasUnread,
  };
}

/**
 * Finds the minimap item closest to a vertical coordinate `y` in content space.
 */
export function findMinimapItemAtY(items, y) {
  if (!items?.length) {
    return null;
  }

  let lo = 0;
  let hi = items.length - 1;
  while (lo < hi) {
    const mid = Math.floor((lo + hi) / 2);
    const item = items[mid];
    if (y > item.y + item.height + ROW_GAP_PX / 2) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return items[lo] || null;
}
