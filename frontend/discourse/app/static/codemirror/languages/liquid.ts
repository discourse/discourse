import { html } from "@codemirror/lang-html";
import { LanguageSupport, StreamLanguage } from "@codemirror/language";
import { Prec } from "@codemirror/state";
import type { CodeEditorParams } from "discourse/lib/code-editor-languages";
import type { LiquidOptions } from "discourse/lib/liquid-language";
import { liquidCompletionSource } from "../lang-liquid/completions.ts";
import { liquidDelimiters } from "../lang-liquid/delimiters.ts";
import {
  LIQUID_COMMENT,
  liquidOver,
  liquidStatementComments,
} from "../lang-liquid/index.ts";

const htmlBase = html();

const BASES = {
  html: new LanguageSupport(htmlBase.language, [
    htmlBase.support,
    Prec.high(htmlBase.language.data.of({ commentTokens: LIQUID_COMMENT })),
  ]),
  text: new LanguageSupport(
    StreamLanguage.define({
      name: "text",
      token(stream) {
        stream.skipToEnd();
        return null;
      },
      languageData: { commentTokens: LIQUID_COMMENT },
    })
  ),
};

const LANGUAGES = {
  html: liquidOver(BASES.html.language),
  text: liquidOver(BASES.text.language),
};

export default function liquidLanguage(
  cmParams: CodeEditorParams,
  options?: LiquidOptions | null
): LanguageSupport {
  const base = options?.base === "text" ? "text" : "html";
  const language = LANGUAGES[base];

  return new LanguageSupport(language, [
    BASES[base].support,
    language.data.of({
      autocomplete: liquidCompletionSource(options ?? {}),
      commentTokens: LIQUID_COMMENT,
      closeBrackets: { brackets: ["(", "[", "'", '"'] },
    }),
    liquidStatementComments(options?.tags?.includes("#") ?? true),
    liquidDelimiters,
  ]);
}
