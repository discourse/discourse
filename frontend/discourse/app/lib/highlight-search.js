import { isEmpty } from "@ember/utils";
import { SEARCH_PHRASE_REGEXP } from "discourse/lib/constants";
import highlightHTML from "discourse/lib/highlight-html";
import { stripSearchFilters } from "discourse/lib/search";

export const CLASS_NAME = "search-highlight";

export default function (elem, term, opts = {}) {
  if (!isEmpty(term)) {
    // filters such as "order:latest" are part of the query, not the text
    let words = (stripSearchFilters(term) || term)
      .match(new RegExp(`${SEARCH_PHRASE_REGEXP}|[^\\s]+`, "g"))
      .map((w) => w.replace(/^"(.*)"$/, "$1"));

    const highlightOpts = {};
    if (!opts.defaultClassName) {
      highlightOpts.className = CLASS_NAME;
    }
    highlightHTML(elem, words, highlightOpts);
  }
}
