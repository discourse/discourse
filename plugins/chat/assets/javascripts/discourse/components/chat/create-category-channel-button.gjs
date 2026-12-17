import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import CreateChannelModal from "discourse/plugins/chat/discourse/components/chat/modal/create-channel";

export default class ChatCreateCategoryChannelButton extends Component {
  @service chatGuardian;
  @service modal;

  get visible() {
    return (
      this.chatGuardian.canUseChat() &&
      this.args.category?.can_create_chat_channel
    );
  }

  @action
  openModal() {
    this.modal.show(CreateChannelModal, {
      model: { category: this.args.category },
    });
  }

  <template>
    {{#if this.visible}}
      <DButton
        class="btn-default create-category-chat-channel"
        @action={{this.openModal}}
        @icon="plus"
        @label="chat.create_channel.category_button"
      />
    {{/if}}
  </template>
}
