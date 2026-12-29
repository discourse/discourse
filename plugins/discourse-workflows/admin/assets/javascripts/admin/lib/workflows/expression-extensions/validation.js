import { i18n } from "discourse-i18n";
import { HOVER_TIME } from "./hover-tooltip.js";

function renderMessage() {
  const element = document.createElement("div");
  element.className = "cm-wf-hover-tooltip cm-wf-hover-tooltip--error";
  element.textContent = i18n(
    "discourse_workflows.expression_language.unclosed_expression"
  );
  return element;
}

export function buildValidation({ cmLanguage, cmView }) {
  const { syntaxTree } = cmLanguage;
  const { Decoration, hoverTooltip, ViewPlugin } = cmView;

  const errorMark = Decoration.mark({ class: "cm-wf-error" });

  // An unclosed expression is an error from its opening to the end of the
  // input. A stray brace after it parses as text, so it need not come last.
  function unclosedFrom(state) {
    for (
      let node = syntaxTree(state).topNode.firstChild;
      node;
      node = node.nextSibling
    ) {
      if (
        node.name === "Expression" &&
        node.lastChild?.name !== "CloseExpression"
      ) {
        return node.from;
      }
    }
    return null;
  }

  const marks = ViewPlugin.fromClass(
    class {
      decorations;

      constructor(view) {
        this.decorations = this.build(view.state);
      }

      update(update) {
        if (
          update.docChanged ||
          syntaxTree(update.startState) !== syntaxTree(update.state)
        ) {
          this.decorations = this.build(update.state);
        }
      }

      build(state) {
        const from = unclosedFrom(state);
        return from === null
          ? Decoration.none
          : Decoration.set([errorMark.range(from, state.doc.length)]);
      }
    },
    { decorations: (plugin) => plugin.decorations }
  );

  // Hover tooltips share one box, placed at the earliest of them. Anchoring at
  // the hovered word keeps the box, and any docs in it, next to the pointer.
  const explain = hoverTooltip(
    (view, pos, side) => {
      const from = unclosedFrom(view.state);
      if (from === null || pos < from || (pos === from && side < 0)) {
        return null;
      }

      const word = view.state.wordAt(pos);
      return {
        pos: Math.max(word?.from ?? pos, from),
        end: word?.to ?? pos,
        above: true,
        create: () => ({ dom: renderMessage() }),
      };
    },
    // Opens together with the docs, and goes once the input changes.
    { hoverTime: HOVER_TIME, hideOn: (transaction) => transaction.docChanged }
  );

  return [marks, explain];
}
