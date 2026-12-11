import { sass } from "@codemirror/lang-sass";
import type { LanguageSupport } from "@codemirror/language";

export default function scssLanguage(): LanguageSupport {
  return sass({ indented: false });
}
