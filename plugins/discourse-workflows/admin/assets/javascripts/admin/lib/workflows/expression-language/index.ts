import { waitForPromise } from "@ember/test-waiters";
import type { CodeEditorParams } from "discourse/lib/code-editor-languages";
import { loadCodeEditorLanguage } from "discourse/lib/code-editor-languages";
import type { buildExpressionUtils } from "./expression-utils.ts";
import type { JavaScriptBuilder } from "./language.ts";

let pending: Promise<void> | null;
let build:
  | ((params: CodeEditorParams) => ReturnType<typeof buildExpressionUtils>)
  | null;

// Extension builders run synchronously when the editor is created, so the
// grammar, its helpers and the nested JavaScript parser must be loaded first.
export function loadExpressionLanguage() {
  pending ??= waitForPromise(
    Promise.all([
      loadCodeEditorLanguage("javascript"),
      import("./expression-utils.ts"),
    ]).then(
      ([javascript, { buildExpressionUtils }]) => {
        build = (cmParams) =>
          buildExpressionUtils(cmParams, javascript as JavaScriptBuilder);
      },
      (error) => {
        pending = null;
        throw error;
      }
    )
  );

  return pending;
}

export function expressionUtils(cmParams: CodeEditorParams) {
  if (!build) {
    throw new Error(
      "loadExpressionLanguage() must resolve before building expression extensions"
    );
  }
  return build(cmParams);
}

/** @internal */
export function resetExpressionLanguageForTesting() {
  pending = null;
  build = null;
}
