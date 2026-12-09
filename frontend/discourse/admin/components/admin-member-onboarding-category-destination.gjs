import Component from "@glimmer/component";
import { action } from "@ember/object";
import Category from "discourse/models/category";
import CategoryChooser from "discourse/select-kit/components/category-chooser";
import { i18n } from "discourse-i18n";

export default class AdminMemberOnboardingCategoryDestination extends Component {
  get selectedId() {
    const match = this.args.value
      ?.split(/[?#]/)[0]
      .match(/^\/c\/(?:.+\/)?(\d+)\/?$/);
    return match ? Number(match[1]) : null;
  }

  @action
  selectCategory(id) {
    this.args.onChange(Category.findById(id)?.path ?? "");
  }

  <template>
    <CategoryChooser
      @disabled={{@disabled}}
      @id={{@id}}
      @onChange={{this.selectCategory}}
      @options={{hash
        clearable=true
        allowUncategorized=true
        none="category.choose"
        headerAriaLabel=(i18n "admin.config.member_onboarding.links.category")
      }}
      @value={{this.selectedId}}
    />
  </template>
}
