import { sanitizeAsync } from "discourse/lib/text";

const MARKER_VALUES = {
  "data-suggested-edit-item": /^\d+$/,
  "data-suggested-edit-variant": /^(?:diff|before|after)$/,
};

// Mirrors the post history modal so diff classes and oneboxes survive, while
// embeds are always dropped from previews.
function sanitizeOptions() {
  return {
    features: {
      editHistory: true,
      fullPostMarkers: true,
      historyOneboxes: true,
      previewGaps: true,
    },
    allowListed: {
      editHistory: { custom: (tag, attr) => attr === "class" },
      fullPostMarkers: {
        custom: (tag, attr, value) => MARKER_VALUES[attr]?.test(value),
      },
      historyOneboxes: ["header", "article", "div[style]"],
      previewGaps: ["div[aria-hidden=true]"],
    },
    allowedIframes: [],
  };
}

export async function sanitizePreviewHtml(html) {
  return html ? await sanitizeAsync(html, sanitizeOptions()) : null;
}

async function sanitizeFullPost(fullPost) {
  if (!fullPost?.items?.length) {
    return null;
  }

  return {
    html: await sanitizePreviewHtml(fullPost.html),
    items: fullPost.items.map((item) => ({
      changeIds: item.change_ids,
      kind: item.kind,
      excerpt: item.excerpt,
    })),
  };
}

export default async function sanitizeRenderedPreview(preview) {
  if (!preview?.available) {
    return {
      available: false,
      unavailableReason: preview?.unavailable_reason ?? "error",
    };
  }

  const changes = await Promise.all(
    (preview.changes || []).map(async (change) => {
      if (!change.available) {
        return [
          change.id,
          {
            available: false,
            unavailableReason: change.unavailable_reason,
          },
        ];
      }

      const [inline, sideBySide] = await Promise.all([
        sanitizePreviewHtml(change.inline),
        sanitizePreviewHtml(change.side_by_side),
      ]);
      return [change.id, { available: true, inline, sideBySide }];
    })
  );

  const gaps = Array.isArray(preview.gaps)
    ? await Promise.all(
        preview.gaps.map(async (gap) => ({
          id: gap.id,
          before_change_id: gap.before_change_id,
          after_change_id: gap.after_change_id,
          raw: gap.raw,
          covered: gap.covered,
          html: await sanitizePreviewHtml(gap.html),
        }))
      )
    : null;

  return {
    available: true,
    changes: new Map(changes),
    gaps,
    fullPost: await sanitizeFullPost(preview.full_post),
  };
}
