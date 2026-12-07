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
} from "./completions-data.js";
import { expressionLanguage } from "./language.js";
import {
  analyzePropertyAccess,
  isInsideExpressionAt,
  resolveNodeValue,
} from "./tree-utils.js";

function section(name, rank) {
  return { name, rank };
}

// Rank 1 is left for the sections an editor adds after the recommended ones.
function sections() {
  const name = (key) =>
    i18n(`discourse_workflows.expression_docs.sections.${key}`);

  return {
    recommended: section(name("recommended"), 0),
    properties: section(name("properties"), 2),
    methods: section(name("methods"), 3),
    metadata: section(name("metadata"), 4),
    globals: section(name("globals"), 5),
  };
}

function methodsForType(value) {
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

export function buildExpressionUtils(cmParams, javascript) {
  const { syntaxTree } = cmParams.cmLanguage;

  return {
    expressionLanguage: () => expressionLanguage(cmParams, javascript),
    analyzePropertyAccess: (state, pos) =>
      analyzePropertyAccess(syntaxTree(state), state, pos),
    resolveNodeValue,
    isInsideExpression: (context) =>
      isInsideExpressionAt(syntaxTree(context.state), context.pos),
    isInsideExpressionAt: (state, pos) =>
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
