import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import CreatePrivateSubcategory from "discourse/components/modal/create-private-subcategory";
import DButton from "discourse/ui-kit/d-button";

export default class CreatePrivateSubcategoryButton extends Component {
  @service modal;
  @service siteSettings;

  get canCreateSubcategory() {
    const category = this.args.category;
    return (
      category?.can_create_private_subcategory &&
      category.ancestors.length < this.siteSettings.max_category_nesting
    );
  }

  @action
  openModal() {
    this.modal.show(CreatePrivateSubcategory, {
      model: { category: this.args.category },
    });
  }

  <template>
    {{#if this.canCreateSubcategory}}
      <DButton
        class="btn-default create-private-subcategory"
        @action={{this.openModal}}
        @icon="lock"
        @label="category.create_private_subcategory.button"
      />
    {{/if}}
  </template>
}
