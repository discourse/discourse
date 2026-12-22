import MiniTagChooser from "discourse/select-kit/components/mini-tag-chooser";
import { selectKitOptions } from "discourse/select-kit/components/select-kit";
import { i18n } from "discourse-i18n";

@selectKitOptions({ headerAriaLabel: null })
export default class BoardsLabelTagChooser extends MiniTagChooser {
  excludedTagIds = [];

  modifyNoSelection() {
    return this.defaultItem(null, i18n("boards.manage.labels_pick_tag"));
  }

  search(filter) {
    const data = {
      q: filter || "",
      limit: this.maxTagSearchResults,
      excludeSynonyms: true,
    };

    if (this.excludedTagIds.length) {
      data.selected_tag_ids = this.excludedTagIds;
    }

    return this.tagUtils.searchTags("/tags/filter/search", data, (json) =>
      this._transformJson(json)
    );
  }
}
