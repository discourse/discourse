import MiniTagChooser from "discourse/select-kit/components/mini-tag-chooser";
import { selectKitOptions } from "discourse/select-kit/components/select-kit";
import { i18n } from "discourse-i18n";

@selectKitOptions({ headerAriaLabel: null })
export default class BoardsLabelTagChooser extends MiniTagChooser {
  excludedTagNames = [];

  modifyNoSelection() {
    return this.defaultItem(null, i18n("boards.manage.labels_pick_tag"));
  }

  async search(filter) {
    const results = await super.search(filter);
    const excluded = this.excludedTagNames.map((name) => name.toLowerCase());
    return results?.filter((tag) => !excluded.includes(tag.name.toLowerCase()));
  }
}
