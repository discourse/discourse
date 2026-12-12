import type { EditorState } from "@codemirror/state";
import type { CodeEditorParams } from "discourse/lib/code-editor-languages";
import { i18n } from "discourse-i18n";
import {
  ARRAY_METHODS,
  BOOLEAN_METHODS,
  DATE_METHODS,
  GLOBAL_COMPLETIONS,
  GLOBAL_DOCS,
  GLOBAL_STATIC_METHODS,
  lookupMethodDoc,
  NUMBER_METHODS,
  STRING_METHODS,
} from "./completions-data.ts";
import type { JavaScriptBuilder } from "./language.ts";
import { expressionLanguage } from "./language.ts";
import {
  analyzePropertyAccess,
  isInsideExpressionAt,
  resolveNodeValue,
} from "./tree-utils.ts";

function section(name: string, rank: number) {
  return { name, rank };
}

// Rank 1 is left for the sections an editor adds after the recommended ones.
function sections() {
  const name = (key: string): string =>
    i18n(`discourse_workflows.expression_docs.sections.${key}`);

  return {
    recommended: section(name("recommended"), 0),
    properties: section(name("properties"), 2),
    methods: section(name("methods"), 3),
    metadata: section(name("metadata"), 4),
    globals: section(name("globals"), 5),
  };
}

function methodsForType(value: unknown) {
  if (value === null || value === undefined) {
    return [];
  }
  if (Array.isArray(value)) {
    return ARRAY_METHODS;
  }
  if (value instanceof Date) {
    return DATE_METHODS;
  }
  switch (typeof value) {
    case "string":
      return STRING_METHODS;
    case "number":
      return NUMBER_METHODS;
    case "boolean":
      return BOOLEAN_METHODS;
    default:
      return [];
  }
}

export function buildExpressionUtils(
  cmParams: CodeEditorParams,
  javascript: JavaScriptBuilder
) {
  const { syntaxTree } = cmParams.cmLanguage;

  return {
    expressionLanguage: () => expressionLanguage(cmParams, javascript),
    analyzePropertyAccess: (state: EditorState, pos: number) =>
      analyzePropertyAccess(syntaxTree(state), state, pos),
    resolveNodeValue,
    isInsideExpression: (context: { state: EditorState; pos: number }) =>
      isInsideExpressionAt(syntaxTree(context.state), context.pos),
    isInsideExpressionAt: (state: EditorState, pos: number) =>
      isInsideExpressionAt(syntaxTree(state), pos),
    lookupMethodDoc,
    methodsForType,
    section,
    globalDocs: GLOBAL_DOCS,
    sections: sections(),
    globalCompletions: GLOBAL_COMPLETIONS,
    globalStaticMethods: GLOBAL_STATIC_METHODS,
  };
}
