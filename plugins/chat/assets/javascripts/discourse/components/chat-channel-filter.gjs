import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import closeOnEscape from "discourse/float-kit/modifiers/close-on-escape";
import DButton from "discourse/ui-kit/d-button";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

export default class ChatChannelFilter extends Component {
  @service site;

  @action
  search(event) {
    this.args.filter.search(event.target.value);
  }

  <template>
    <div class="chat-channel__filter-bar">
      <DFilterInput
        class="no-blur"
        placeholder={{i18n "chat.search.title"}}
        @containerClass="chat-channel__filter-input"
        @filterAction={{this.search}}
        @icons={{hash left=(unless this.site.mobileView "magnifying-glass")}}
        @onClearInput={{@filter.clear}}
        @value={{@filter.query}}
        {{dAutoFocus}}
        {{closeOnEscape @onClose}}
      />
      <DButton
        class="btn-transparent btn-small no-text chat-channel__filter-close"
        @action={{@onClose}}
        @ariaLabel="chat.search.close"
        @icon="xmark"
        @title="chat.search.close"
      />
    </div>
  </template>
}
