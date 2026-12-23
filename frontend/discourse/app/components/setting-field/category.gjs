import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import CategoryChooser from "discourse/select-kit/components/category-chooser";
import DSelectCategory from "discourse/ui-kit/select/recipes/categories/d-select-category";
import { i18n } from "discourse-i18n";

export default class SettingFieldCategory extends Component {
  @service siteSettings;

  get categoryId() {
    const id = parseInt(this.args.field.value, 10);
    return isNaN(id) ? null : id;
  }

  @action
  onChange(categoryId) {
    this.args.field.set(String(categoryId ?? ""));
  }

  <template>
    <@field.Control>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelectCategory
          @clearMode="button"
          @disabled={{@field.disabled}}
          @emit="ids"
          @onChange={{this.onChange}}
          @permission="create"
          @texts={{hash
            ariaLabel=@field.title
            placeholder=(i18n "admin.site_settings.no_category")
          }}
          @uncategorized={{true}}
          @value={{this.categoryId}}
        />
      {{else}}
        <CategoryChooser
          @onChange={{this.onChange}}
          @options={{hash
            allowUncategorized=true
            autoInsertNoneItem=true
            disabled=@field.disabled
            none="admin.site_settings.no_category"
          }}
          @value={{this.categoryId}}
        />
      {{/if}}
    </@field.Control>
  </template>
}
