import { json, jsonParseLinter } from "@codemirror/lang-json";
import { forceParsing, syntaxTree } from "@codemirror/language";
import { type Diagnostic, linter } from "@codemirror/lint";
import type { Extension } from "@codemirror/state";
import { type EditorView, ViewPlugin } from "@codemirror/view";
import { i18n } from "discourse-i18n";

const parseJson = jsonParseLinter();

// CodeMirror may stop parsing beyond the viewport. Resume in short slices
// only when linting needs the rest of the document.
const backgroundParse = ViewPlugin.define((view) => {
  let timer: number | undefined;
  function stop() {
    window.clearInterval(timer);
    timer = undefined;
  }
  return {
    resume() {
      timer ??= window.setInterval(() => {
        if (forceParsing(view, view.state.doc.length, 8)) {
          stop();
        }
      }, 50);
    },
    destroy: stop,
  };
});

function jsonDiagnostics(view: EditorView): Diagnostic[] {
  const { state } = view;
  const text = state.doc.toString();
  if (!text.trim()) {
    return [];
  }

  const tree = syntaxTree(state);

  const [syntaxError] = parseJson(view);
  if (tree.length < text.length) {
    view.plugin(backgroundParse)?.resume();
    return syntaxError ? [syntaxError] : [];
  }
  if (syntaxError) {
    // Some browsers omit the position from their syntax error message.
    const cursor = tree.cursor();
    do {
      if (cursor.type.isError) {
        let { from, to } = cursor;
        if (from === to && to === text.length) {
          to = text.trimEnd().length;
          from = Math.max(0, to - 1);
        }
        return [{ ...syntaxError, from, to }];
      }
    } while (cursor.next());
    return [syntaxError];
  }

  const diagnostics: Diagnostic[] = [];
  const objects: Set<string>[] = [];
  tree.iterate({
    enter(node) {
      if (node.name === "Object") {
        objects.push(new Set());
      } else if (node.name === "PropertyName") {
        const key: string = JSON.parse(text.slice(node.from, node.to));
        const keys = objects[objects.length - 1]!;
        if (keys.has(key)) {
          diagnostics.push({
            from: node.from,
            to: node.to,
            severity: "warning",
            message: i18n("code_editor.duplicate_json_key", { key }),
          });
        }
        keys.add(key);
      }
    },
    leave(node) {
      if (node.name === "Object") {
        objects.pop();
      }
    },
  });
  return diagnostics;
}

export default function jsonSupport(): Extension {
  return [
    json(),
    backgroundParse,
    linter(jsonDiagnostics, {
      needsRefresh: ({ startState, state }) =>
        syntaxTree(startState) !== syntaxTree(state) &&
        syntaxTree(state).length === state.doc.length,
    }),
  ];
}
