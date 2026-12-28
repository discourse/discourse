import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelectPermission from "discourse/ui-kit/select/recipes/permissions/d-select-permission";
import { i18n } from "discourse-i18n";

const PERMISSIONS = [
  {
    id: "view",
    name: i18n("styleguide.sections.select.recipes.permission.view"),
    description: i18n(
      "styleguide.sections.select.recipes.permission.view_description"
    ),
  },
  {
    id: "edit",
    name: i18n("styleguide.sections.select.recipes.permission.edit"),
    description: i18n(
      "styleguide.sections.select.recipes.permission.edit_description"
    ),
  },
];

export default class PermissionRecipeExample extends Component {
  @tracked value = "view";

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectPermission
      @onChange={{this.change}}
      @options={{PERMISSIONS}}
      @value={{this.value}}
    />
  </template>
}
