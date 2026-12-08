import type { SQLConfig } from "@codemirror/lang-sql";
import { PostgreSQL, sql } from "@codemirror/lang-sql";
import type { LanguageSupport } from "@codemirror/language";
import type { CodeEditorParams } from "discourse/lib/code-editor-languages";

/** `schema` maps table names to their columns, each a name or completion. */
export default function sqlLanguage(
  cmParams: CodeEditorParams,
  options?: Pick<SQLConfig, "schema"> | null
): LanguageSupport {
  return sql({ dialect: PostgreSQL, schema: options?.schema });
}
