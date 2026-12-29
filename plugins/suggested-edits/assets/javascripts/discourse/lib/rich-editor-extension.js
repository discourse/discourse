import { diffHunks } from "./diff-hunks.js";
import keepSourceFormatting from "./keep-source-formatting.js";

const LIST_MARKER = /^[ \t]*([-*+])[ \t]+\S/m;

/**
 * While a suggestion is composed, marks what differs from the original post and
 * keeps the formatting of what wasn't edited.
 *
 * @param {(context: PluginContext) => { originalRaw: string, raw: string } | null} getSuggestion
 *   The markdown of the post and of the suggestion so far, or null when the editor isn't composing one.
 * @returns {RichEditorExtension}
 */
const buildRichEditorExtension = (getSuggestion) => ({
  serializeNode: ({ getContext }) => ({
    bullet_list(state, node) {
      const originalRaw = getSuggestion(getContext())?.originalRaw;
      const marker = originalRaw?.match(LIST_MARKER)?.[1] ?? "*";
      state.renderList(node, "  ", () => `${marker} `);
    },
  }),

  transformMarkdown({
    getContext,
    utils: { convertFromMarkdown, convertToMarkdown },
  }) {
    const normalize = (markdown) =>
      convertToMarkdown(convertFromMarkdown(markdown));
    let source;
    let normalizedSource;
    let published;

    return (edited) => {
      const suggestion = getSuggestion(getContext());
      if (!suggestion) {
        return edited;
      }

      // Anything else than what was last published was loaded into the editor.
      if (suggestion.raw !== published) {
        source = suggestion.raw;
        normalizedSource = normalize(source);
      }

      published = keepSourceFormatting({
        source,
        edited,
        normalize,
        normalizedSource,
      });
      return published;
    };
  },

  plugins({
    getContext,
    pmModel: { Fragment },
    pmState: { Plugin, PluginKey },
    pmView: { Decoration, DecorationSet },
    utils: { convertFromMarkdown, convertToMarkdown },
  }) {
    const pluginKey = new PluginKey("suggested-edit-markers");
    const blockMarkdown = new WeakMap();

    // Images and oneboxes are resolved after the post is loaded, which replaces
    // their nodes without changing what they are saved as.
    function toBlockMarkdown(node) {
      if (!blockMarkdown.has(node)) {
        blockMarkdown.set(node, convertToMarkdown(Fragment.from(node)));
      }
      return blockMarkdown.get(node);
    }

    function blocksOf(doc) {
      const blocks = [];
      doc.forEach((node, offset) => blocks.push({ node, offset }));

      // The editor keeps an empty paragraph after a last block of another type.
      const last = blocks.at(-1)?.node;
      if (last?.type.name === "paragraph" && last.content.size === 0) {
        blocks.pop();
      }
      return blocks;
    }

    // Map a character offset within node.textContent to a document position.
    // Mentions and the like have text there but are a single position in the
    // document, so an offset inside one moves to its start or its end.
    function charOffsetToDocPos(node, blockPos, charOffset, { atEnd }) {
      let resultPos = blockPos + node.nodeSize - 1;
      let chars = 0;
      let found = false;

      node.descendants((child, pos) => {
        if (found) {
          return false;
        }
        const text = child.isText
          ? child.text
          : child.type.spec.leafText?.(child);
        if (!text) {
          return;
        }

        if (chars + text.length >= charOffset) {
          let offset = charOffset - chars;
          if (!child.isText && offset > 0) {
            offset = atEnd || offset === text.length ? child.nodeSize : 0;
          }
          resultPos = blockPos + 1 + pos + offset;
          found = true;
          return false;
        }
        chars += text.length;
      });

      return resultPos;
    }

    function addInlineDecorations(decorations, node, originalNode, blockPos) {
      const currentText = node.textContent;
      const originalText = originalNode.textContent;

      if (currentText === originalText) {
        return;
      }

      let prefixLen = 0;
      const minLen = Math.min(currentText.length, originalText.length);
      while (
        prefixLen < minLen &&
        currentText[prefixLen] === originalText[prefixLen]
      ) {
        prefixLen++;
      }

      let suffixLen = 0;
      while (
        suffixLen < minLen - prefixLen &&
        currentText[currentText.length - 1 - suffixLen] ===
          originalText[originalText.length - 1 - suffixLen]
      ) {
        suffixLen++;
      }

      const changedFrom = prefixLen;
      const changedTo = currentText.length - suffixLen;

      if (changedFrom >= changedTo) {
        return;
      }

      const from = charOffsetToDocPos(node, blockPos, changedFrom, {
        atEnd: false,
      });
      const to = charOffsetToDocPos(node, blockPos, changedTo, { atEnd: true });

      decorations.push(
        Decoration.inline(from, to, {
          class: "suggested-edit-changed-text",
        })
      );
    }

    function markBlock(decorations, { node, offset }, className = "") {
      decorations.push(
        Decoration.node(offset, offset + node.nodeSize, {
          class: `suggested-edit-changed-block ${className}`.trim(),
        })
      );
    }

    function buildDecorations(doc, originalBlocks) {
      const decorations = [];
      const blocks = blocksOf(doc);
      const hunks = diffHunks(
        originalBlocks.map(({ node }) => toBlockMarkdown(node)),
        blocks.map(({ node }) => toBlockMarkdown(node))
      );

      for (const { start, end, newStart, newEnd } of hunks) {
        if (newStart === newEnd && blocks.length > 0) {
          // Nothing is left of deleted blocks, so mark where they were.
          markBlock(decorations, blocks[Math.min(newStart, blocks.length - 1)]);
        }

        blocks.slice(newStart, newEnd).forEach((block, i) => {
          if (start + i < end) {
            markBlock(decorations, block);
            addInlineDecorations(
              decorations,
              block.node,
              originalBlocks[start + i].node,
              block.offset
            );
          } else {
            markBlock(decorations, block, "suggested-edit-new-block");
          }
        });
      }

      return decorations.length
        ? DecorationSet.create(doc, decorations)
        : DecorationSet.empty;
    }

    const inactive = {
      originalRaw: null,
      originalBlocks: null,
      decorations: DecorationSet.empty,
    };

    return new Plugin({
      key: pluginKey,
      state: {
        init: () => inactive,
        apply(tr, value, _oldState, newState) {
          const originalRaw = getSuggestion(getContext())?.originalRaw;
          if (!originalRaw) {
            return inactive;
          }

          const sameOriginal = originalRaw === value.originalRaw;
          if (sameOriginal && !tr.docChanged) {
            return value;
          }

          const originalBlocks = sameOriginal
            ? value.originalBlocks
            : blocksOf(convertFromMarkdown(originalRaw));
          return {
            originalRaw,
            originalBlocks,
            decorations: buildDecorations(newState.doc, originalBlocks),
          };
        },
      },
      props: {
        decorations(state) {
          return pluginKey.getState(state)?.decorations ?? DecorationSet.empty;
        },
      },
    });
  },
});

export default buildRichEditorExtension;
