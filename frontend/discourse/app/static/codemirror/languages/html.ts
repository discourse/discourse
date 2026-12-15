import { html } from "@codemirror/lang-html";
import type { LanguageSupport } from "@codemirror/language";

export default function htmlLanguage(): LanguageSupport {
  return html();
}
