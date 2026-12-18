import Component from "@glimmer/component";
import { action } from "@ember/object";
import CategoryChooser from "discourse/select-kit/components/category-chooser";

export default class SettingFieldCategory extends Component {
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
    </@field.Control>
  </template>
}
