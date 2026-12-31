import {
  applyInlineOneboxes,
  cachedInlineOnebox,
} from "pretty-text/inline-oneboxer";
import { load } from "pretty-text/oneboxer";
import { Fragment, Slice } from "prosemirror-model";
import { PluginKey, Selection } from "prosemirror-state";
import { ajax } from "discourse/lib/ajax";
import escapeRegExp from "discourse/lib/escape-regexp";
import {
  getLinkify,
  isWhiteSpace,
} from "discourse/static/prosemirror/lib/markdown-it";
import { i18n } from "discourse-i18n";
import {
  hasLeadingSpace,
  isTopLevel,
  ONEBOX_HREF,
} from "discourse-markdown-it/features/onebox";
import OneboxRenderStep from "../lib/onebox-render-step.js";

export const oneboxPluginKey = new PluginKey("onebox");

/**
 * Returns "full" if the link at `pos` is alone on its line at the document
 * root (renders as a block preview), "inline" otherwise (title-only preview).
 */
export function oneboxTypeAtPos(doc, pos) {
  const $pos = doc.resolve(pos);
  const parent = $pos.parent;
  const index = $pos.index();
  const prev = index > 0 ? parent.child(index - 1) : null;
  const next = index < parent.childCount - 1 ? parent.child(index + 1) : null;
  const isAlone =
    (!prev || prev.type.name === "hard_break") &&
    (!next ||
      next.type.name === "hard_break" ||
      hasTrailingWhitespaceOnly(doc, pos));
  return $pos.depth === 1 && parent.type.name === "paragraph" && isAlone
    ? "full"
    : "inline";
}

function isNestedDoc(doc) {
  return doc.type !== doc.type.schema.topNodeType;
}

const ONEBOX_NODE_TYPES = new Set(["onebox", "onebox_line", "onebox_inline"]);

const oneboxSlotsCache = new WeakMap();

function oneboxSlots(doc) {
  let slots = oneboxSlotsCache.get(doc);
  if (slots) {
    return slots;
  }

  slots = [];
  doc.descendants((node, pos) => {
    if (takesOneboxSlot(doc, node, pos)) {
      slots.push({ pos, order: cookedOrder(doc, pos) });
    }
  });
  slots.sort((a, b) => a.order - b.order);

  oneboxSlotsCache.set(doc, slots);
  return slots;
}

function cookedOrder(doc, pos) {
  const $pos = doc.resolve(pos);
  for (let depth = $pos.depth; depth > 0; depth--) {
    const node = $pos.node(depth);
    if (node.isInline && !node.isLeaf && !node.inlineContent) {
      return doc.content.size + pos;
    }
  }
  return pos;
}

function bareLink(node) {
  if (node?.isText && node.marks.length === 1) {
    const [mark] = node.marks;
    if (mark.type.name === "link" && mark.attrs.markup === "linkify") {
      return mark;
    }
  }
}

function previewHref(node, parent, index) {
  if (node?.type.name === "onebox_inline") {
    return node.attrs.url;
  }
  const link = bareLink(node);
  // Formatting can split one link into several text nodes.
  if (
    link &&
    !link.isInSet(parent.maybeChild(index - 1)?.marks ?? []) &&
    !link.isInSet(parent.maybeChild(index + 1)?.marks ?? [])
  ) {
    return link.attrs.href;
  }
}

function matchesUrlAt(text, url, index) {
  return getLinkify()
    .match(text)
    ?.some((match) => match.index === index && match.raw === url);
}

function takesOneboxSlot(doc, node, pos) {
  if (ONEBOX_NODE_TYPES.has(node.type.name)) {
    return true;
  }

  const href = bareLink(node)?.attrs.href;

  if (!href || !ONEBOX_HREF.test(href)) {
    return false;
  }

  return oneboxTypeAtPos(doc, pos) === "full" || !isTopLevel(href);
}

function oneboxesPastLimit(doc, maxOneboxes) {
  return new Set(
    oneboxSlots(doc)
      .slice(maxOneboxes)
      .map((slot) => slot.pos)
  );
}

function oneboxToLink(state, tr, node, pos, marks) {
  const { url } = node.attrs;
  const link = state.schema.marks.link.create({
    href: node.attrs.href ?? url,
    markup: "linkify",
  });
  const text = state.schema.text(url, link.addToSet(marks));

  tr.replaceWith(
    tr.mapping.map(pos),
    tr.mapping.map(pos + node.nodeSize),
    node.isBlock ? state.schema.nodes.paragraph.create(null, text) : text
  );
}

export function isPastOneboxLimit(doc, pos, maxOneboxes) {
  const order = cookedOrder(doc, pos);
  return (
    oneboxSlots(doc).filter((slot) => slot.order < order).length >= maxOneboxes
  );
}

function renderCard(node) {
  const dom = document.createElement("div");
  dom.dataset.oneboxSrc = node.attrs.url;
  dom.classList.add("onebox-wrapper");
  dom.innerHTML = node.attrs.html;
  return dom;
}

/** @type {RichEditorExtension} */
const extension = {
  markdownFeatures: ["onebox"],
  nodeSpec: {
    onebox: {
      attrs: { url: {}, html: {} },
      selectable: true,
      leafText: (node) => node.attrs.url,
      group: "block",
      draggable: true,
      parseDOM: [
        {
          tag: "div.onebox-wrapper, aside.onebox",
          getAttrs({ dataset: { oneboxSrc: url } }) {
            return url && !/\s/.test(url) ? { url, html: null } : false;
          },
        },
      ],
      toDOM: renderCard,
    },
    onebox_line: {
      attrs: { url: {}, href: {}, html: {} },
      inline: true,
      group: "inline",
      draggable: true,
      leafText: (node) => node.attrs.url,
      toDOM: (node) => [
        "a",
        { href: node.attrs.href, "data-markup": "linkify" },
        node.attrs.url,
      ],
    },
    onebox_inline: {
      attrs: { url: {}, title: {} },
      inline: true,
      leafText: (node) => node.attrs.url,
      group: "inline",
      selectable: true,
      draggable: true,
      parseDOM: [
        {
          tag: "a.inline-onebox",
          getAttrs(dom) {
            return { url: dom.getAttribute("href"), title: dom.textContent };
          },
          priority: 60,
        },
      ],
      toDOM(node) {
        return [
          "a",
          {
            class: "inline-onebox",
            href: node.attrs.url,
            contentEditable: true,
          },
          node.attrs.title,
        ];
      },
    },
  },
  nodeViews: {
    onebox_line: () => (node) => ({ dom: renderCard(node) }),
  },
  parse: {
    // Keep the space that makes the cooked onebox rule render the link inline.
    inline(state, token) {
      const children = token.children.flatMap((child, index) =>
        isLinkifyOpen(child) && hasLeadingSpace(token, index)
          ? [{ type: "text", content: " " }, child]
          : [child]
      );

      state.parseTokens(children);
      return true;
    },
  },
  serializeNode: {
    onebox(state, node) {
      state.ensureNewLine();
      state.write(`${node.attrs.url}\n\n`);
    },
    onebox_line(state, node) {
      state.text(node.attrs.url, false);
    },
    onebox_inline(state, node, parent, index) {
      const { url } = node.attrs;
      const prev = parent.maybeChild(index - 1)?.text;
      if (
        !isWhiteSpace(state.out, state.out.length - 1) &&
        (!prev || !matchesUrlAt(prev + url, url, prev.length))
      ) {
        state.write(" ");
      }

      state.text(url, false);
      state.linkifyEnd = state.out.length;

      const next = parent.maybeChild(index + 1)?.text;
      if (next && !isWhiteSpace(next, 0) && !matchesUrlAt(url + next, url, 0)) {
        state.write(" ");
      }
    },
  },

  plugins({
    pmState: { Plugin },
    pmHistory: { closeHistory, redoDepth, undoDepth },
    pmView: { Decoration, DecorationSet },
    getContext,
  }) {
    const failedUrls = { full: new Set(), inline: new Set() };
    const maxOneboxes = () => getContext().siteSettings.max_oneboxes_per_post;

    // Scans for linkified URLs and creates onebox loading decorations.
    // `forceUrl` bypasses selection/topLevel/failed checks for that URL.
    function scanForOneboxLinks(doc, decoSet, tr, forceUrl, leftBlock) {
      const decorations = [];
      if (isNestedDoc(doc)) {
        return decorations;
      }

      const pastLimit = oneboxesPastLimit(doc, maxOneboxes());
      const { from, to } = leftBlock ?? { from: 0, to: doc.content.size };
      doc.nodesBetween(from, to, (node, pos, parent, index) => {
        const inlineCard = node.type.name === "onebox_inline";
        if (leftBlock && !inlineCard) {
          return;
        }
        const href = previewHref(node, parent, index);
        if (
          href &&
          (inlineCard || getLinkify().test(node.text)) &&
          !pastLimit.has(pos) &&
          decoSet.find(pos, pos + node.nodeSize).length === 0
        ) {
          const isForced = forceUrl === href;
          let oneboxType = oneboxTypeAtPos(doc, pos);
          if (inlineCard) {
            if (
              oneboxType !== "full" ||
              selectionInSameBlock(doc, pos, tr.selection)
            ) {
              return;
            }
          } else if (!isForced && !isOutsideSelection(pos, node.nodeSize, tr)) {
            return;
          }

          // Hold a trailing-whitespace link inline while the cursor is on its
          // line, so the user can keep typing.
          if (
            !isForced &&
            oneboxType === "full" &&
            hasTrailingWhitespaceOnly(doc, pos) &&
            selectionInSameBlock(doc, pos, tr.selection)
          ) {
            oneboxType = "inline";
          }

          if (!isForced && isTopLevel(href) && oneboxType === "inline") {
            return;
          }

          if (!isForced && failedUrls[oneboxType].has(href)) {
            return;
          }

          decorations.push(
            Decoration.inline(
              pos,
              pos + node.nodeSize,
              { class: "onebox-loading", nodeName: "span" },
              {
                oneboxUrl: href,
                oneboxType,
                forceRetry: isForced,
              }
            )
          );
        }
      });
      return decorations;
    }

    function activeDecorations(state) {
      const set = plugin.getState(state);
      if (redoDepth(state) === 0) {
        return set;
      }
      // Automatic previews wait while Redo is available. Only explicit requests are loading.
      return set.remove(
        set.find(undefined, undefined, (spec) => !spec.forceRetry)
      );
    }

    const isPastedOnebox = (node) =>
      node?.type.name === "onebox" && !node.attrs.html;

    const pastedOneboxPlugin = new Plugin({
      appendTransaction(transactions, _prevState, state) {
        if (!transactions.some((tr) => tr.docChanged)) {
          return;
        }

        const tr = state.tr;
        state.doc.descendants((node, pos) => {
          if (isPastedOnebox(node)) {
            oneboxToLink(state, tr, node, pos, node.marks);
          }
        });

        if (isPastedOnebox(state.selection.node)) {
          const end = tr.doc.resolve(tr.mapping.map(state.selection.to));
          tr.setSelection(Selection.near(end, -1));
        }

        return tr.docChanged ? tr : null;
      },
    });

    const plugin = new Plugin({
      key: oneboxPluginKey,
      state: {
        init() {
          return DecorationSet.empty;
        },
        apply(tr, set, oldState) {
          const meta = tr.getMeta(plugin);

          if (meta?.removeDecorations) {
            set = set.remove(meta.removeDecorations);
          }

          set = set.map(tr.mapping, tr.doc);
          if (meta?.forceOneboxUrl) {
            set = set.remove(
              set.find(
                undefined,
                undefined,
                (spec) =>
                  spec.oneboxUrl === meta.forceOneboxUrl && !spec.forceRetry
              )
            );
          }

          let leftBlock;
          if (!tr.docChanged) {
            if (meta?.inlineOneboxes) {
              const decosToUpdate = set.find(
                undefined,
                undefined,
                (spec) =>
                  spec.oneboxType === "inline" &&
                  spec.oneboxUrl &&
                  meta.inlineOneboxes.hasOwnProperty(spec.oneboxUrl)
              );

              const newDecorations = decosToUpdate.map((decoration) =>
                Decoration.inline(
                  decoration.from,
                  decoration.to,
                  { class: "onebox-loading", nodeName: "span" },
                  {
                    oneboxUrl: decoration.spec.oneboxUrl,
                    oneboxType: decoration.spec.oneboxType,
                    oneboxTitle: meta.inlineOneboxes[decoration.spec.oneboxUrl],
                    oneboxDataLoaded: true,
                    forceRetry: decoration.spec.forceRetry,
                  }
                )
              );

              set = set.remove(decosToUpdate).add(tr.doc, newDecorations);
            }

            if (meta?.oneboxContent) {
              const { url, html } = meta.oneboxContent;

              const decosToUpdate = set.find(
                undefined,
                undefined,
                (spec) => spec.oneboxType === "full" && spec.oneboxUrl === url
              );

              const newDecorations = decosToUpdate.map((decoration) => {
                return Decoration.inline(
                  decoration.from,
                  decoration.to,
                  { class: "onebox-loading", nodeName: "span" },
                  {
                    oneboxUrl: decoration.spec.oneboxUrl,
                    oneboxType: decoration.spec.oneboxType,
                    oneboxDataLoaded: true,
                    oneboxHtml: html,
                    forceRetry: decoration.spec.forceRetry,
                  }
                );
              });

              set = set.remove(decosToUpdate).add(tr.doc, newDecorations);
            }

            if (!meta?.forceOneboxUrl && !meta?.removeDecorations?.length) {
              if (!tr.selectionSet || oldState.selection.eq(tr.selection)) {
                return set;
              }
              leftBlock = topBlockRange(tr.doc, oldState.selection.from);
              if (
                tr.selection.from >= leftBlock.from &&
                tr.selection.to <= leftBlock.to
              ) {
                return set;
              }
            }
          }

          const decorations = scanForOneboxLinks(
            tr.doc,
            set,
            tr,
            meta?.forceOneboxUrl,
            leftBlock
          );

          return set.add(tr.doc, decorations);
        },
      },

      props: {
        decorations: activeDecorations,
        transformCopied(slice) {
          if (slice.size !== 1) {
            // Keep destination text from joining a card URL at either edge.
            const { content, openStart, openEnd } = slice;
            const startsWithCard =
              openStart === 1 &&
              content.firstChild?.firstChild?.type.name === "onebox_line";
            const endsWithCard =
              openEnd === 1 &&
              content.lastChild?.lastChild?.type.name === "onebox_line";
            return startsWithCard || endsWithCard
              ? new Slice(
                  content,
                  startsWithCard ? 0 : openStart,
                  endsWithCard ? 0 : openEnd
                )
              : slice;
          }
          const card = slice.content.firstChild?.isTextblock
            ? slice.content.firstChild.firstChild
            : slice.content.firstChild;
          if (card?.type.name === "onebox_line") {
            return new Slice(
              Fragment.from(card.type.schema.nodes.onebox.create(card.attrs)),
              0,
              0
            );
          }
          return slice;
        },
      },

      view() {
        const pendingUrls = { inline: new Set(), full: new Set() };

        return {
          update(view) {
            const decorations = activeDecorations(view.state);

            this.processNew(view, decorations);
            this.processLoaded(view, decorations);
          },

          processNew(view, allDecorations) {
            const decorations = allDecorations.find(
              undefined,
              undefined,
              (spec) =>
                !spec.oneboxDataLoaded &&
                !pendingUrls[spec.oneboxType].has(spec.oneboxUrl)
            );

            const inlineUrls = new Set();

            for (const dec of decorations) {
              if (
                !dec.spec.forceRetry &&
                failedUrls[dec.spec.oneboxType].has(dec.spec.oneboxUrl)
              ) {
                continue;
              }

              pendingUrls[dec.spec.oneboxType].add(dec.spec.oneboxUrl);

              if (dec.spec.oneboxType === "inline") {
                inlineUrls.add(dec.spec.oneboxUrl);
              }

              // Full onebox, one by one
              if (dec.spec.oneboxType === "full") {
                const { oneboxUrl, forceRetry } = dec.spec;

                if (forceRetry) {
                  failedUrls.full.delete(oneboxUrl);
                }

                processOnebox(oneboxUrl, getContext(), { refresh: forceRetry })
                  .then((html) => {
                    pendingUrls.full.delete(oneboxUrl);
                    if (html) {
                      view.dispatch(
                        view.state.tr.setMeta(plugin, {
                          oneboxContent: { url: oneboxUrl, html },
                        })
                      );
                    } else {
                      failedUrls.full.add(oneboxUrl);
                      removeLoadingDecorations(view, oneboxUrl, "full");
                      if (forceRetry) {
                        showPreviewFailedToast();
                      }
                    }
                  })
                  .catch(() => {
                    pendingUrls.full.delete(oneboxUrl);
                    failedUrls.full.add(oneboxUrl);
                    removeLoadingDecorations(view, oneboxUrl, "full");
                    if (forceRetry) {
                      showPreviewFailedToast();
                    }
                  });
              }
            }

            // Inline oneboxes, batched
            if (inlineUrls.size) {
              loadInlineOneboxes(inlineUrls, getContext())
                .then((inlineOneboxes) => {
                  for (const url of inlineUrls) {
                    pendingUrls.inline.delete(url);
                  }

                  if (Object.keys(inlineOneboxes).length > 0) {
                    view.dispatch(
                      view.state.tr.setMeta(plugin, { inlineOneboxes })
                    );
                  }
                })
                .catch(() => {
                  for (const url of inlineUrls) {
                    pendingUrls.inline.delete(url);
                    failedUrls.inline.add(url);
                  }
                  removeLoadingDecorations(view, inlineUrls, "inline");
                });
            }
          },

          processLoaded(view, allDecorations) {
            const decorations = allDecorations.find(
              undefined,
              undefined,
              (spec) => spec.oneboxDataLoaded
            );

            const removeDecorations = [];
            const sortedDecos = decorations.sort((a, b) => b.from - a.from);
            const tr = view.state.tr;

            for (const decoration of sortedDecos) {
              const $pos = tr.doc.resolve(decoration.from);
              const nodeAtPos = $pos.nodeAfter;
              const inlineCard = nodeAtPos?.type.name === "onebox_inline";
              const href = previewHref(nodeAtPos, $pos.parent, $pos.index());
              if (
                href !== decoration.spec.oneboxUrl ||
                isPastOneboxLimit(
                  view.state.doc,
                  decoration.from,
                  maxOneboxes()
                ) ||
                nodeAtPos.nodeSize !== decoration.to - decoration.from ||
                $pos.textOffset !== 0 ||
                (inlineCard &&
                  (decoration.spec.oneboxType !== "full" ||
                    selectionInSameBlock(
                      tr.doc,
                      decoration.from,
                      tr.selection
                    ))) ||
                (decoration.spec.oneboxType === "full" &&
                  oneboxTypeAtPos(tr.doc, decoration.from) !== "full")
              ) {
                removeDecorations.push(decoration);
                continue;
              }

              if (decoration.spec.oneboxType === "inline") {
                if (decoration.spec.oneboxTitle) {
                  const oneboxNode =
                    view.state.schema.nodes.onebox_inline.create({
                      url: nodeAtPos.text,
                      title: decoration.spec.oneboxTitle,
                    });

                  OneboxRenderStep.replace(
                    tr,
                    decoration.from,
                    decoration.to,
                    oneboxNode
                  );
                } else {
                  failedUrls.inline.add(decoration.spec.oneboxUrl);
                  if (decoration.spec.forceRetry) {
                    showPreviewFailedToast();
                  }
                }
              } else if (decoration.spec.oneboxType === "full") {
                if (decoration.spec.oneboxHtml) {
                  const { schema } = view.state;
                  const attrs = {
                    url: inlineCard ? nodeAtPos.attrs.url : nodeAtPos.text,
                    html: decoration.spec.oneboxHtml,
                  };
                  if (
                    $pos.nodeBefore?.type === schema.nodes.hard_break ||
                    $pos.parent.maybeChild($pos.index() + 1)?.type ===
                      schema.nodes.hard_break
                  ) {
                    OneboxRenderStep.replace(
                      tr,
                      decoration.from,
                      decoration.to,
                      schema.nodes.onebox_line.create({
                        ...attrs,
                        href,
                      })
                    );
                  } else {
                    const card = schema.nodes.onebox.create(attrs);
                    const content =
                      $pos.after() === tr.doc.content.size
                        ? [card, schema.nodes.paragraph.create()]
                        : card;
                    OneboxRenderStep.replace(
                      tr,
                      $pos.before(),
                      $pos.after(),
                      content
                    );
                  }
                } else {
                  failedUrls.full.add(decoration.spec.oneboxUrl);
                }
              }

              removeDecorations.push(decoration);
            }

            if (removeDecorations.length || tr.docChanged) {
              tr.setMeta(plugin, { removeDecorations });
              const recordPreview =
                tr.docChanged &&
                (undoDepth(view.state) > 0 ||
                  removeDecorations.some((deco) => deco.spec.forceRetry));
              if (recordPreview) {
                closeHistory(tr);
              } else {
                tr.setMeta("addToHistory", false);
              }
              view.dispatch(tr);
              if (recordPreview) {
                view.dispatch(closeHistory(view.state.tr));
              }
            }
          },
        };
      },

      appendTransaction(transactions, prevState, state) {
        if (
          !transactions.some((tr) => tr.docChanged) ||
          isNestedDoc(state.doc)
        ) {
          return;
        }

        const tr = state.tr;
        const [render, ...appended] = transactions;
        if (
          render.steps.length &&
          render.steps.every((step) => step instanceof OneboxRenderStep)
        ) {
          // Rendering or undoing a preview should preserve the surrounding selection.
          let selection = prevState.selection.map(render.doc, render.mapping);
          for (const next of appended) {
            selection = next.selectionSet
              ? next.selection
              : selection.map(next.doc, next.mapping);
          }
          if (!selection.eq(state.selection)) {
            tr.setSelection(selection);
          }
        }
        const pastLimit = oneboxesPastLimit(state.doc, maxOneboxes());

        // a marked-up url no longer oneboxes, and the preview can't show it
        state.doc.descendants((node, nodePos) => {
          if (
            node.type.name === "onebox_line" &&
            (node.marks.length ||
              oneboxTypeAtPos(state.doc, nodePos) !== "full") &&
            !pastLimit.has(nodePos)
          ) {
            oneboxToLink(state, tr, node, nodePos, node.marks);
          } else if (node.type.name === "onebox_inline" && node.marks.length) {
            tr.setNodeMarkup(tr.mapping.map(nodePos), null, node.attrs, []);
          }
        });

        for (const pos of pastLimit) {
          const node = state.doc.nodeAt(pos);
          if (!ONEBOX_NODE_TYPES.has(node.type.name)) {
            continue;
          }

          oneboxToLink(state, tr, node, pos, node.marks);
        }

        return tr.docChanged || tr.selectionSet ? tr : null;
      },
    });

    function removeLoadingDecorations(view, urls, type) {
      const urlSet = typeof urls === "string" ? new Set([urls]) : new Set(urls);
      const decoState = plugin.getState(view.state);
      const toRemove = decoState.find(
        undefined,
        undefined,
        (spec) => spec.oneboxType === type && urlSet.has(spec.oneboxUrl)
      );
      if (toRemove.length) {
        view.dispatch(
          view.state.tr.setMeta(plugin, { removeDecorations: toRemove })
        );
      }
    }

    function showPreviewFailedToast() {
      getContext().toasts.default({
        duration: "short",
        data: {
          message: i18n("composer.link_toolbar.preview_failed"),
        },
      });
    }

    return [pastedOneboxPlugin, plugin];
  },
};

function isLinkifyOpen(token) {
  return (
    token.type === "link_open" &&
    token.markup === "linkify" &&
    token.info === "auto"
  );
}

// True when the link at `pos` is followed only by a single whitespace-only text
// node (a trailing space the markdown parser trims, so it still cooks to full).
function hasTrailingWhitespaceOnly(doc, pos) {
  const $pos = doc.resolve(pos);
  const parent = $pos.parent;
  const index = $pos.index();

  if (index !== parent.childCount - 2) {
    return false;
  }

  const next = parent.child(index + 1);
  return next.isText && [...next.text].every((char) => isWhiteSpace(char));
}

function topBlockRange(doc, pos) {
  const clamped = Math.max(0, Math.min(pos, doc.content.size));
  const $pos = doc.resolve(clamped);

  if ($pos.depth === 0) {
    const after = $pos.nodeAfter;
    if (after) {
      return { from: clamped, to: clamped + after.nodeSize };
    }
    const before = $pos.nodeBefore;
    if (before) {
      return { from: clamped - before.nodeSize, to: clamped };
    }
    return { from: clamped, to: clamped };
  }

  return { from: $pos.before(1), to: $pos.after(1) };
}

function selectionInSameBlock(doc, pos, selection) {
  const { from, to } = topBlockRange(doc, pos);
  return selection.from >= from && selection.to <= to;
}

function isOutsideSelection(from, to, tr) {
  const { selection, doc } = tr;

  const nodeEnd = from + to;

  if (selection.from <= nodeEnd && selection.to >= from) {
    return false;
  }

  const text = doc.textBetween(
    selection.to < from ? selection.to : nodeEnd,
    selection.to < from ? from : selection.from,
    " ",
    " "
  );

  for (let i = 0; i < text.length; i++) {
    if (isWhiteSpace(text[i])) {
      return true;
    }
  }

  return false;
}

// Dummy element to pass to the oneboxer
// To avoid this, we need to refactor both oneboxer APIs
const dummyElement = {
  replaceWith() {},
  classList: { remove() {}, add() {}, contains: () => false },
  dataset: {},
};

async function loadInlineOneboxes(urls, { categoryId, topicId }) {
  const oneboxes = {};
  const elems = {};

  for (const url of urls) {
    const cached = cachedInlineOnebox(url);
    if (cached) {
      oneboxes[url] = cached.title;
    } else {
      elems[url] = [{ ...dummyElement }];
    }
  }

  await applyInlineOneboxes(elems, ajax, { categoryId, topicId });

  for (const [url, [onebox]] of Object.entries(elems)) {
    oneboxes[url] = onebox.innerText;
  }

  return oneboxes;
}

async function processOnebox(href, { topicId, categoryId }, opts = {}) {
  const html = await new Promise((onResolve) => {
    load({
      topicId,
      categoryId,
      elem: { ...dummyElement, href },
      onResolve,
      ajax,
      refresh: opts.refresh ?? false,
    });
  });

  // Not a <a href="url">url</a> onebox response
  if (
    new RegExp(
      `^<a href=["']${escapeRegExp(href)}["'].*>${escapeRegExp(href)}</a>$`
    ).test(html)
  ) {
    return;
  }

  return html;
}

export default extension;
