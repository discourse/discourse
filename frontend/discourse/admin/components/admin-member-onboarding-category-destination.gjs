import Component from "@glimmer/component";
import { action } from "@ember/object";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import { i18n } from "discourse-i18n";

export default class AdminMemberOnboardingCategoryDestination extends Component {
  get selectedId() {
    const match = this.args.value
      ?.split(/[?#]/)[0]
      .match(/^\/c\/(?:.+\/)?(\d+)\/?$/);
    return match ? Number(match[1]) : null;
  }

  @action
  selectCategory(category) {
    this.args.onChange(category?.path ?? "");
  }

  <template>
    <DSelectCategory
      @clearMode="button"
      @disabled={{@disabled}}
      @id={{@id}}
      @onChange={{this.selectCategory}}
      @texts={{hash
        ariaLabel=(i18n "admin.config.member_onboarding.links.category")
        placeholder=(i18n "category.choose")
      }}
      @uncategorized={{true}}
      @value={{this.selectedId}}
    />
  </template>
}
