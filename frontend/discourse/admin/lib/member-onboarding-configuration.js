import { tracked } from "@glimmer/tracking";
import { ajax } from "discourse/lib/ajax";

const CONFIGURATION_URL = "/admin/config/member-onboarding.json";
const EMPTY_PREVIEW = { completed_ids: [], minimized: false, dismissed: false };

export default class MemberOnboardingConfiguration {
  static async load() {
    return new MemberOnboardingConfiguration(await ajax(CONFIGURATION_URL));
  }

  @tracked saving = false;

  #preview = tracked(EMPTY_PREVIEW);
  #saved;

  constructor(saved) {
    this.#saved = tracked(saved);
  }

  get items() {
    return this.#saved.value.items;
  }

  get suggestions() {
    return this.#saved.value.suggestions;
  }

  get full() {
    return this.items.length >= this.#saved.value.max_items;
  }

  get previewChecklist() {
    return { ...this.#preview.value, items: this.items };
  }

  findItem(id) {
    return this.items.find((item) => item.id === id);
  }

  isUnmodifiedSuggestion(item) {
    return this.#saved.value.unmodified_seed_ids.includes(item.id);
  }

  async save(items, { optimistic = false } = {}) {
    const previous = this.#saved.value;
    this.saving = true;
    if (optimistic) {
      this.#saved.value = { ...previous, items };
    }
    try {
      this.#saved.value = await ajax(CONFIGURATION_URL, {
        type: "PUT",
        data: JSON.stringify({ items, revision: previous.revision }),
        contentType: "application/json",
      });
      this.#forgetRemovedItems();
    } catch (error) {
      this.#saved.value = previous;
      throw error;
    } finally {
      this.saving = false;
    }
  }

  updatePreview({ item_id, completed, ...state }) {
    const { completed_ids, minimized, dismissed } = this.#preview.value;
    const remaining = completed_ids.filter((id) => id !== item_id);
    const checked = completed ? [...remaining, item_id] : remaining;
    this.#preview.value = {
      minimized,
      dismissed:
        dismissed || (completed && checked.length === this.items.length),
      ...state,
      completed_ids: checked,
    };
    return this.previewChecklist;
  }

  resetPreview() {
    this.#preview.value = EMPTY_PREVIEW;
  }

  #forgetRemovedItems() {
    const preview = this.#preview.value;
    this.#preview.value = {
      ...preview,
      completed_ids: preview.completed_ids.filter((id) => this.findItem(id)),
    };
  }
}
