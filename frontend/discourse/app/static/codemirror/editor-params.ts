import * as cmAutocomplete from "@codemirror/autocomplete";
import * as cmLanguage from "@codemirror/language";
import * as cmState from "@codemirror/state";
import * as cmView from "@codemirror/view";
import * as lezerCommon from "@lezer/common";
import * as lezerHighlight from "@lezer/highlight";
import * as lezerLr from "@lezer/lr";
import type { CodeEditorParams } from "discourse/lib/code-editor-languages";

export function buildCodeEditorParams(): CodeEditorParams {
  return {
    cmAutocomplete,
    cmLanguage,
    cmState,
    cmView,
    lezerCommon,
    lezerHighlight,
    lezerLr,
  };
}
