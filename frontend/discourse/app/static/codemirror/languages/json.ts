import { json, jsonLanguage, jsonParseLinter } from "@codemirror/lang-json";
import { ensureSyntaxTree } from "@codemirror/language";
import { type Diagnostic, linter } from "@codemirror/lint";
import type { Extension } from "@codemirror/state";
import type { EditorView } from "@codemirror/view";
import type { CodeEditorParams } from "discourse/lib/code-editor-languages";
import { i18n } from "discourse-i18n";

const parseJson = jsonParseLinter();

function jsonDiagnostics(view: EditorView): Diagnostic[] {
  const { state } = view;
  const text = state.doc.toString();
  if (!text.trim()) {
    return [];
  }

  const tree =
    ensureSyntaxTree(state, state.doc.length) ??
    jsonLanguage.parser.parse(text);

  const [syntaxError] = parseJson(view);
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

/** Enable `lint` for inline syntax errors and duplicate property warnings. */
export default function jsonSupport(
  _params: CodeEditorParams,
  options?: { lint?: boolean }
): Extension {
  return options?.lint ? [json(), linter(jsonDiagnostics)] : json();
}
