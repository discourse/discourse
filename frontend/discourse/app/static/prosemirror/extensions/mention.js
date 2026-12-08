import { mentionRegex } from "pretty-text/mentions";
import { ajax } from "discourse/lib/ajax";
import { uniqueItemsFromArray } from "discourse/lib/array-tools";
import getURL from "discourse/lib/get-url";
import { isBoundary } from "discourse/static/prosemirror/lib/markdown-it";
import { i18n } from "discourse-i18n";

function unicodeEnabled({ getContext }) {
  return getContext().siteSettings.unicodeUsernames;
}

const resolvedMentionRegex = mentionRegex(unicodeEnabled);

/** @type {RichEditorExtension} */
const extension = {
  markdownFeatures: ["mentions"],
  nodeSpec: {
    mention: {
      attrs: { name: {} },
      inline: true,
      leafText: (node) => `@${node.attrs.name}`,
      group: "inline",
      draggable: true,
      selectable: false,
      parseDOM: [
        {
          priority: 60,
          tag: "a.mention, a.mention-group",
          preserveWhitespace: "full",
          getAttrs: (dom) => {
            let name = dom.getAttribute("data-name");
            if (!name) {
              const clone = dom.cloneNode(true);
              clone
                .querySelectorAll("img.user-status")
                .forEach((el) => el.remove());
              name = clone.textContent.trim().slice(1);
            }
            return { name };
          },
        },
      ],
      toDOM: (node) => {
        return [
          "a",
          {
            class: "mention",
            "data-name": node.attrs.name,
          },
          `@${node.attrs.name}`,
        ];
      },
    },
  },
  inputRules: {
    match: new RegExp(
      `(^|\\W)(${resolvedMentionRegex.source}) $`,
      `${resolvedMentionRegex.flags}`
    ),
    handler: (state, match, start, end) => {
      const { $from } = state.selection;
      if ($from.nodeBefore?.type === state.schema.nodes.mention) {
        return null;
      }
      const mentionStart = start + match[1].length;
      const name = match[2].slice(1);

      return state.tr.replaceWith(mentionStart, end, [
        state.schema.nodes.mention.create({ name }),
        state.schema.text(" "),
      ]);
    },
    options: { undoable: false },
  },

  parse: {
    mention: {
      block: "mention",
      getAttrs: (token, tokens, i) => ({
        // this is not ideal, but working around the mention_open/close structure
        // a text is expected just after the mention_open token
        name: tokens.splice(i + 1, 1)[0].content.slice(1),
      }),
    },
  },

  serializeNode: {
    mention(state, node, parent, index) {
      state.flushClose();
      if (!isBoundary(state.out, state.out.length - 1)) {
        state.write(" ");
      }

      state.write(`@${node.attrs.name}`);

      const nextSibling =
        parent.childCount > index + 1 ? parent.child(index + 1) : null;
      if (nextSibling?.isText && !isBoundary(nextSibling.text, 0)) {
        state.write(" ");
      }
    },
  },

  plugins({ pmState: { Plugin, PluginKey }, getContext }) {
    const key = new PluginKey("mention");

    return new Plugin({
      key,
      view() {
        const validity = new Map();
        return {
          update(view, previousState) {
            if (view.state.doc !== previousState.doc) {
              this.processMentionNodes(view);
            }
          },
          async processMentionNodes(view) {
            if (this.processing) {
              return;
            }

            this.processing = true;
            try {
              let doc;
              do {
                doc = view.state.doc;
                const names = [];
                doc.descendants((node) => {
                  if (node.type.name === "mention") {
                    names.push(node.attrs.name);
                  }
                });
                if (!names.length) {
                  return;
                }

                const context = getContext();
                await fetchMentions(names, context, validity);
                if (view.isDestroyed) {
                  return;
                }

                const everyone = [
                  context.siteSettings.here_mention,
                  ...(context.globalMentions ?? []),
                ].map((name) => name.toLowerCase());
                const tr = view.state.tr;
                // Edits during the lookup may have moved or replaced mentions.
                view.state.doc.descendants((node, pos) => {
                  if (node.type.name !== "mention") {
                    return;
                  }
                  const name = node.attrs.name.toLowerCase();
                  if (
                    !everyone.includes(name) &&
                    validity.get(name) === false
                  ) {
                    const start = tr.mapping.map(pos);
                    tr.replaceWith(
                      start,
                      start + node.nodeSize,
                      view.state.schema.text(`@${node.attrs.name}`)
                    );
                  }
                });
                if (tr.docChanged) {
                  view.dispatch(tr.setMeta("addToHistory", false));
                }
              } while (doc !== view.state.doc);
            } finally {
              this.processing = false;
            }
          },
        };
      },
    });
  },
};

async function fetchMentions(names, context, validity) {
  // only fetch new mentions that are not already validated
  names = uniqueItemsFromArray(names).filter((name) => {
    const lower = name.toLowerCase();
    return !validity.has(lower);
  });

  if (!names.length) {
    return;
  }

  const response = await ajax("/composer/mentions", {
    data: { names, topic_id: context.topicId },
  });

  names.forEach((name) => {
    const lowerName = name.toLowerCase();

    validity.set(
      lowerName,
      response.users.includes(lowerName) || !!response.groups[lowerName]
    );

    checkMentionWarning(name, response, context);
  });
}

function checkMentionWarning(name, response, context) {
  const hereCount = parseInt(response?.here_count, 10) || 0;
  const maxMentions = parseInt(
    response?.max_users_notified_per_group_mention,
    10
  );
  const lowerName = name.toLowerCase();
  const group = response.groups[lowerName];

  let reason;
  let body;

  if (hereCount > 0) {
    body = i18n(`composer.here_mention`, {
      here: context.siteSettings.here_mention,
      count: hereCount,
    });
  } else if (response.users.includes(lowerName)) {
    reason = response.user_reasons?.[lowerName];

    if (reason) {
      body = i18n(`composer.cannot_see_mention.${reason}`, {
        username: name,
      });
    }
  } else if (group) {
    const userCount = group.user_count || 0;
    const notifiedCount = group.notified_count || 0;
    reason = response.group_reasons?.[lowerName];

    const groupLink = getURL(`/g/${name}/members`);

    if (reason) {
      body = i18n(`composer.cannot_see_group_mention.${reason}`, {
        group: name,
        count: notifiedCount,
      });
    } else if (notifiedCount > maxMentions) {
      body = i18n("composer.group_mentioned_limit", {
        group: `@${name}`,
        count: maxMentions,
        group_link: groupLink,
      });
    } else if (userCount > 0) {
      const translationKey =
        userCount >= 5
          ? "composer.larger_group_mentioned"
          : "composer.group_mentioned";

      body = i18n(translationKey, {
        group: `@${name}`,
        count: userCount,
        group_link: groupLink,
      });
    }
  }

  // only the post composer has a messages area
  if (body && context.appEvents.has("composer-messages:create")) {
    context.appEvents.trigger("composer-messages:create", {
      extraClass: "custom-body",
      templateName: "education",
      body,
    });
  }
}

export default extension;
