import { json, jsonParseLinter } from "@codemirror/lang-json";
import {
  forceParsing,
  syntaxTree,
  syntaxTreeAvailable,
} from "@codemirror/language";
import { type Diagnostic, linter } from "@codemirror/lint";
import type { Extension } from "@codemirror/state";
import { type EditorView, ViewPlugin, type ViewUpdate } from "@codemirror/view";
import { i18n } from "discourse-i18n";

const parseJson = jsonParseLinter();

// CodeMirror can stop parsing beyond the viewport. Finish in short slices
// so offscreen duplicate keys are checked without blocking a large paste.
const parseWholeDocument = ViewPlugin.fromClass(
  class {
    timer?: number;

    constructor(view: EditorView) {
      this.schedule(view);
    }

    update({ docChanged, view }: ViewUpdate) {
      if (docChanged) {
        this.schedule(view);
      }
    }

    schedule(view: EditorView) {
      window.clearTimeout(this.timer);
      if (!syntaxTreeAvailable(view.state)) {
        this.timer = window.setTimeout(() => {
          if (!forceParsing(view, view.state.doc.length, 8)) {
            this.schedule(view);
          }
        }, 50);
      }
    }

    destroy() {
      window.clearTimeout(this.timer);
    }
  }
);

function jsonDiagnostics(view: EditorView): Diagnostic[] {
  const { state } = view;
  const text = state.doc.toString();
  if (!text.trim()) {
    return [];
  }

  const tree = syntaxTree(state);

  const [syntaxError] = parseJson(view);
  if (tree.length < text.length) {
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
    parseWholeDocument,
    linter(jsonDiagnostics, {
      needsRefresh: ({ startState, state }) =>
        syntaxTree(startState) !== syntaxTree(state) &&
        syntaxTree(state).length === state.doc.length,
    }),
  ];
}
