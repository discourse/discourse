import Component from "@glimmer/component";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";

export default class ChatNavbarFilter extends Component {
  @service chatStateManager;

  <template>
    {{#unless this.chatStateManager.isDrawerCollapsed}}
      <DButton
        class="btn-transparent c-navbar__filter"
        @action={{@onToggleFilter}}
        @icon="discourse-chat-search"
        @title="chat.search.channel_aria_label"
      />
    {{/unless}}
  </template>
}
