import { ajax } from "discourse/lib/ajax";

let searchAliasesPromise;

export function resetEmojiSearchAliases() {
  searchAliasesPromise = undefined;
}

export default async function loadEmojiSearchAliases() {
  searchAliasesPromise ??= ajax("/emojis/search-aliases.json").catch((err) => {
    searchAliasesPromise = undefined;
    throw err;
  });
  return await searchAliasesPromise;
}
