import { i18n } from "discourse-i18n";

function createDetailsNodeView({ pmModel: { DOMSerializer } }) {
  return (node) => {
    const { dom, contentDOM } = DOMSerializer.renderSpec(
      document,
      node.type.spec.toDOM(node)
    );

    return {
      dom,
      contentDOM,

      // Toggling is local to the editor. Rebuilding the summary interrupts its transition.
      ignoreMutation(mutation) {
        return mutation.target === dom && mutation.attributeName === "open";
      },
    };
  };
}

function createSummaryNodeView() {
  return (_node, view, getPos) => {
    const pos = getPos();
    if (pos == null || !view.state.doc.resolve(pos).parent.attrs.ai) {
      return null;
    }

    const dom = document.createElement("summary");
    const contentDOM = document.createElement("span");
    const badge = document.createElement("span");
    badge.className = "ai-badge";
    badge.dataset.aiLabel = i18n("post.ai_generated");
    badge.title = i18n("post.ai_generated_title");
    badge.contentEditable = false;
    dom.append(contentDOM, badge);
    return { dom, contentDOM };
  };
}

/** @type {RichEditorExtension} */
const extension = {
  markdownFeatures: ["details"],
  nodeViews: { details: createDetailsNodeView, summary: createSummaryNodeView },

  nodeSpec: {
    details: {
      attrs: { ai: { default: false } },
      content: "summary block+",
      group: "block",
      selectable: true,
      defining: true,
      isolating: true,
      parseDOM: [
        {
          tag: "details",
          getAttrs: (dom) => ({ ai: dom.classList.contains("ai-quote") }),
        },
      ],
      toDOM: (node) => [
        "details",
        {
          open: true,
          class: node.attrs.ai ? "ai-quote" : undefined,
        },
        0,
      ],
    },
    summary: {
      content: "inline*",
      parseDOM: [
        {
          tag: "details.ai-quote > summary",
          contentElement: (dom) =>
            dom.querySelector(
              ":scope > .ai-badge, :scope > .ai-details-label"
            ) && dom.firstElementChild?.matches("span")
              ? dom.firstElementChild
              : dom,
        },
        { tag: "summary" },
      ],
      toDOM: () => ["summary", 0],
    },
  },
  parse: {
    bbcode_open(state, token) {
      if (token.tag === "details") {
        state.openNode(state.schema.nodes.details, {
          ai: token.attrGet("class") === "ai-quote",
        });
        return true;
      }

      if (token.tag === "summary") {
        state.openNode(state.schema.nodes.summary);
        return true;
      }
    },
    bbcode_close(state, token) {
      if (token.tag === "details" || token.tag === "summary") {
        state.closeNode();
        return true;
      }
    },
  },
  serializeNode: {
    details(state, node) {
      state.renderContent(node);
      state.write("[/details]\n\n");
    },
    summary(state, node, details) {
      if (node.content.childCount > 0) {
        state.write('[details="');
        node.content.forEach(
          (child) =>
            child.text &&
            state.text(child.text.replace(/"/g, "“"), state.inAutolink)
        );
        state.write('"');
      } else {
        state.write("[details");
      }
      if (details.attrs?.ai) {
        state.write(" ai");
      }
      state.write("]\n");
    },
  },
};

export default extension;
