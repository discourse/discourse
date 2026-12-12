import { json } from "@codemirror/lang-json";
import type { LanguageSupport } from "@codemirror/language";

export default function jsonLanguage(): LanguageSupport {
  return json();
}
