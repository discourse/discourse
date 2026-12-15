import { javascript } from "@codemirror/lang-javascript";
import type { LanguageSupport } from "@codemirror/language";

export default function javascriptLanguage(): LanguageSupport {
  return javascript();
}
