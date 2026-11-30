import { settled } from "@ember/test-helpers";
import { completeFromList, CompletionContext } from "@codemirror/autocomplete";

/**
 * The editor view behind a rendered code editor, for tests that need to read
 * or drive the document rather than the DOM it paints.
 *
 * @param {Element|string} target the editor element, or a selector for one
 */
export function codeEditorView(target = ".code-editor") {
  const element =
    typeof target === "string" ? document.querySelector(target) : target;

  const editor = element?.querySelector(".codemirror-editor") ?? element;
  return editor?.codemirrorView ?? null;
}

export function codeEditorValue(target) {
  return codeEditorView(target)?.state.doc.toString() ?? null;
}

export async function fillInCodeEditor(target, value) {
  const view = codeEditorView(target);

  view.dispatch({
    changes: { from: 0, to: view.state.doc.length, insert: value },
    userEvent: "input.type",
  });

  await settled();
}

/**
 * The labels the language's completion sources return at `pos` when asked
 * explicitly, before the editor filters them by what is typed. Reading the
 * sources makes an empty list a settled answer; override sources are not read.
 *
 * @param {import("@codemirror/view").EditorView} view
 * @param {number} [pos] defaults to the end of the document
 */
export async function codeEditorCompletions(view, pos = view.state.doc.length) {
  const context = new CompletionContext(view.state, pos, true, view);
  const results = await Promise.all(
    view.state
      .languageDataAt("autocomplete", pos)
      .map((source) =>
        (typeof source === "function" ? source : completeFromList(source))(
          context
        )
      )
  );
  return results.flatMap(
    (result) => result?.options.map((option) => option.label) ?? []
  );
}
