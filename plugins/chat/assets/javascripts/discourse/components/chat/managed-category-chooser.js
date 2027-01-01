import { computed } from "@ember/object";
import CategoryChooser from "discourse/select-kit/components/category-chooser";

// TODO (select-kit-replacement-cleanup): Remove after rollout.
export default class ChatManagedCategoryChooser extends CategoryChooser {
  @computed("categories")
  get content() {
    return this.categories;
  }

  // The list is already complete, so never fall back to searching every category.
  search(filter) {
    if (!filter) {
      return this.content;
    }

    const term = this._normalize(filter);
    return this.content.filter(
      (category) =>
        this._matchCategory(term, category.name) ||
        (category.parentCategory &&
          this._matchCategory(term, category.parentCategory.name))
    );
  }
}
