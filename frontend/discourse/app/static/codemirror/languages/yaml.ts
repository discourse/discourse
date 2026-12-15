import { yaml } from "@codemirror/lang-yaml";
import type { LanguageSupport } from "@codemirror/language";

export default function yamlLanguage(): LanguageSupport {
  return yaml();
}
