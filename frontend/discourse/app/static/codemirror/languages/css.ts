import { css } from "@codemirror/lang-css";
import type { LanguageSupport } from "@codemirror/language";

export default function cssLanguage(): LanguageSupport {
  return css();
}
