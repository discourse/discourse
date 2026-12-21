import closeOnEscape from "discourse/float-kit/modifiers/close-on-escape";
import DButton from "discourse/ui-kit/d-button";
import DFilterInput from "discourse/ui-kit/d-filter-input";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

const search = (filter, event) => filter.search(event.target.value);

const ChatChannelFilter = <template>
  <div class="chat-channel__filter-bar">
    <DFilterInput
      class="no-blur"
      placeholder={{i18n "chat.search.title"}}
      @containerClass="chat-channel__filter-input"
      @filterAction={{fn search @filter}}
      @icons={{hash left="magnifying-glass"}}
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
</template>;

export default ChatChannelFilter;
