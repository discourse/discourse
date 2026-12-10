import { ajax } from "discourse/lib/ajax";
import discourseDebounce from "discourse/lib/debounce";

export function createBotUsernameSuggester(
  owner,
  getFormApi,
  field = "username"
) {
  let suggested = "";
  const isSuggested = (api) => (api.get(field) ?? "") === suggested;

  async function fetchSuggestion(name) {
    if (owner.isDestroying) {
      return;
    }

    let username = "";
    if (name?.trim()) {
      try {
        ({ username } = await ajax(
          "/admin/users/bots/username_suggestion.json",
          { data: { name } }
        ));
      } catch {
        return;
      }
    }

    const api = getFormApi();
    if (owner.isDestroying || api.get("name") !== name || !isSuggested(api)) {
      return;
    }

    suggested = username ?? "";
    await api.set(field, suggested);
  }

  return (name) => {
    if (isSuggested(getFormApi())) {
      discourseDebounce(owner, fetchSuggestion, name, 300);
    }
  };
}
