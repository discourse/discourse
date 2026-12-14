import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import CreatePrivateSubcategory from "discourse/components/modal/create-private-subcategory";
import DButton from "discourse/ui-kit/d-button";

export default class CreatePrivateSubcategoryButton extends Component {
  @service modal;

  @action
  openModal() {
    this.modal.show(CreatePrivateSubcategory, {
      model: { category: this.args.category },
    });
  }

  <template>
    {{#if @category.can_manage_private_space}}
      <DButton
        class="btn-default create-private-subcategory"
        @action={{this.openModal}}
        @icon="lock"
        @title="category.create_private_subcategory.button"
      />
    {{/if}}
  </template>
}
