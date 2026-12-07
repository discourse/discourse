import { i18n } from "discourse-i18n";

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

  // An unclosed expression is an error from its opening to the end of the input.
  function unclosedFrom(state) {
    let from = null;
    syntaxTree(state).iterate({
      enter(node) {
        if (
          from === null &&
          node.name === "Expression" &&
          !state.doc.sliceString(node.from, node.to).endsWith("}}")
        ) {
          from = node.from;
        }
      },
    });
    return from;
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
  const explain = hoverTooltip((view, pos) => {
    const from = unclosedFrom(view.state);
    if (from === null || pos < from) {
      return null;
    }

    const word = view.state.wordAt(pos);
    return {
      pos: word?.from ?? pos,
      end: word?.to ?? pos,
      above: true,
      create: () => ({ dom: renderMessage() }),
    };
  });

  return [marks, explain];
}
