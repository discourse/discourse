import { ajax } from "discourse/lib/ajax";
import { getHashtagAutocompleteCache } from "discourse/lib/hashtag-autocomplete";
import { getHashtagTypeClasses } from "discourse/lib/hashtag-type-registry";
import { emojiUnescape } from "discourse/lib/text";
import { escapeExpression } from "discourse/lib/utilities";
import { isBoundary } from "discourse/static/prosemirror/lib/markdown-it";

// keyed by context too, as each one resolves a slug in its own type order
const VALID_HASHTAGS = new Map();
const INVALID_HASHTAGS = new Set();

function hashtagContext(context) {
  return context.hashtagContext ?? "topic-composer";
}

function cacheKey(context, slug) {
  return `${hashtagContext(context)}:${slug}`;
}

/** @type {RichEditorExtension} */
const extension = {
  markdownFeatures: ["hashtag-autocomplete"],
  nodeSpec: {
    hashtag: {
      leafText: (node) => `#${node.attrs.name}`,
      attrs: {
        name: {},
        processed: { default: false },
      },
      inline: true,
      group: "inline",
      draggable: true,
      selectable: false,
      parseDOM: [
        {
          tag: "a.hashtag-cooked, a.hashtag",
          priority: 60,
          preserveWhitespace: "full",
          getAttrs: (dom) => {
            let name = dom.dataset.name ?? dom.dataset.ref;

            if (!name && dom.dataset.slug) {
              name = `${dom.dataset.slug}${
                dom.dataset.type ? `::${dom.dataset.type}` : ""
              }`;
            }

            name ??= dom.textContent.slice(1);

            return {
              name,
              processed: dom.dataset.processed,
            };
          },
        },
      ],
      toDOM: (node) => {
        return [
          "a",
          {
            class: "hashtag-cooked",
            "data-name": node.attrs.name,
            "data-processed": node.attrs.processed,
          },
          `#${node.attrs.name}`,
        ];
      },
    },
  },

  inputRules: [
    {
      match:
        /(^|\W)(#[\u00C0-\u1FFF\u2C00-\uD7FF\w:-](?:[\u00C0-\u1FFF\u2C00-\uD7FF\w:.-]{0,99}[\u00C0-\u1FFF\u2C00-\uD7FF\w:-])?)\s$/,
      handler: (state, match, start, end) => {
        const hashtagStart = start + match[1].length;
        const name = match[2].slice(1);

        // Don't convert anchors in URLs to hashtags
        const $pos = state.doc.resolve(hashtagStart);
        if (
          $pos.marks().some((mark) => mark.type === state.schema.marks.link)
        ) {
          return false;
        }

        return (
          state.selection.$from.nodeBefore?.type !==
            state.schema.nodes.hashtag &&
          state.tr.replaceWith(hashtagStart, end, [
            state.schema.nodes.hashtag.create({ name }),
            state.schema.text(" "),
          ])
        );
      },
      options: { undoable: false },
    },
  ],

  parse: {
    span_open(state, token, tokens, i) {
      if (token.attrGet("class") === "hashtag-raw") {
        state.openNode(state.schema.nodes.hashtag, {
          // this is not ideal, but working around the span_open/close structure
          // a text is expected just after the span_open token
          name: tokens.splice(i + 1, 1)[0].content.slice(1),
        });
        return true;
      }
    },
    span_close(state) {
      if (state.top().type.name === "hashtag") {
        state.closeNode();
        return true;
      }
    },
  },

  serializeNode: {
    hashtag(state, node, parent, index) {
      state.flushClose();
      if (!isBoundary(state.out, state.out.length - 1)) {
        state.write(" ");
      }

      state.write(`#${node.attrs.name}`);

      const nextSibling =
        parent.childCount > index + 1 ? parent.child(index + 1) : null;
      if (nextSibling?.isText && !isBoundary(nextSibling.text, 0)) {
        state.write(" ");
      }
    },
  },
  plugins({ pmState: { Plugin, PluginKey }, getContext }) {
    const key = new PluginKey("hashtag");

    return new Plugin({
      key,
      view() {
        return {
          update(view) {
            this.processHashtags(view);
          },
          processHashtags(view) {
            const hashtagNames = [];
            const hashtagNodes = [];

            view.state.doc.descendants((node, pos) => {
              if (node.type.name !== "hashtag" || node.attrs.processed) {
                return;
              }

              const name = node.attrs.name;
              hashtagNodes.push({ name, node, pos });
              hashtagNames.push(name);
            });

            if (!hashtagNodes.length) {
              return;
            }

            // process in reverse to avoid issues with position shifts
            hashtagNodes.sort((a, b) => b.pos - a.pos);

            const updateHashtags = async () => {
              const context = getContext();
              await fetchHashtags(hashtagNames, context);

              if (view.isDestroyed) {
                return;
              }

              for (const hashtagNode of hashtagNodes) {
                const { name, node, pos } = hashtagNode;
                const validHashtag = VALID_HASHTAGS.get(
                  cacheKey(context, name.toLowerCase())
                );

                // A newer hashtag may now occupy the same position.
                if (view.state.doc.nodeAt(pos) !== node) {
                  continue;
                }

                let change;
                if (validHashtag) {
                  // mark node as processed so we can skip in future
                  change = view.state.tr.setNodeMarkup(pos, null, {
                    ...node.attrs,
                    processed: true,
                  });
                } else {
                  // replace invalid hashtags with plain text
                  change = view.state.tr.replaceWith(
                    pos,
                    pos + node.nodeSize,
                    view.state.schema.text(`#${name}`)
                  );
                }

                view.dispatch(change.setMeta("addToHistory", false));

                const domNode = view.nodeDOM(pos);
                if (!validHashtag || !domNode) {
                  continue;
                }

                // decorate valid hashtags based on their type
                const displayText = validHashtag?.text || name;
                const tagText =
                  typeof displayText === "string"
                    ? emojiUnescape(escapeExpression(displayText))
                    : displayText;
                const hashtagTypeClass =
                  getHashtagTypeClasses()[validHashtag.type];
                const hashtagIconHTML =
                  validHashtag.iconHtml ||
                  hashtagTypeClass?.generateIconHTML(validHashtag).trim() ||
                  "";

                domNode.innerHTML = `${hashtagIconHTML}${tagText}`;
              }
            };

            updateHashtags();
          },
        };
      },
    });
  },
};

async function fetchHashtags(hashtags, context) {
  const slugs = hashtags.filter(
    (tag) =>
      !VALID_HASHTAGS.has(cacheKey(context, tag)) &&
      !INVALID_HASHTAGS.has(cacheKey(context, tag))
  );

  if (!slugs.length) {
    return;
  }

  const order = context.site.hashtag_configurations[hashtagContext(context)];
  const cache = getHashtagAutocompleteCache(order);
  const cachedItems = [...cache.values()].flat().filter(Boolean);
  cachedItems.forEach((item) => {
    if (slugs.includes(item.ref)) {
      VALID_HASHTAGS.set(cacheKey(context, item.ref), item);
      slugs.splice(slugs.indexOf(item.ref), 1);
    }
  });

  if (!slugs.length) {
    return;
  }

  const response = await ajax("/hashtags", { data: { slugs, order } });

  const validTags = Object.values(response || {})
    .flat()
    .filter(Boolean);

  validTags.forEach((tag) => {
    VALID_HASHTAGS.set(cacheKey(context, tag.ref), tag);
    hashtags.splice(hashtags.indexOf(tag.ref), 1);
  });

  // mark remaining hashtags as invalid to avoid repeated requests
  hashtags.forEach((tag) => INVALID_HASHTAGS.add(cacheKey(context, tag)));
}

export default extension;
