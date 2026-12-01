import Component from "@glimmer/component";
import { concat, hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

/**
 * An inbox's name, then its new and unread messages: a count when the user shows counts, a dot
 * otherwise. Screen readers get the count in words rather than a bare trailing number.
 */
const InboxLabel = <template>
  <span class="messages-dropdown__name">{{@label}}</span>
  {{#if @inbox.unreadCount}}
    <span aria-hidden="true" class="messages-dropdown__count">
      {{~concat "(" @inbox.unreadCount ")"~}}
    </span>
    <span class="sr-only">
      {{~i18n "user.messages.new_or_unread_count" count=@inbox.unreadCount~}}
    </span>
  {{else if @inbox.showUnreadIcon}}
    {{dIcon "circle" class="d-icon-d-unread"}}
    <span class="sr-only">
      {{~i18n "user.messages.has_new_or_unread"~}}
    </span>
  {{/if}}
</template>;

export default class MessagesDropdown extends Component {
  @service currentUser;
  @service siteSettings;

  get currentSelection() {
    return this.args.content.find((item) => item.id === this.args.value);
  }

  get showUnreadIcon() {
    return !this.currentUser.sidebarShowCountOfNewItems;
  }

  @action
  onRegisterApi(api) {
    this.menuApi = api;
  }

  @action
  openInbox(id) {
    this.args.onChange(id);
    this.menuApi.close();
  }

  <template>
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        @clearMode="never"
        @iconField="icon"
        @identifier="messages-dropdown"
        @labelField="label"
        @onChange={{@onChange}}
        @options={{@content}}
        @selectedIcon="check"
        @texts={{hash ariaLabel=(i18n "user.messages.inboxes")}}
        @value={{@value}}
        @valueField="id"
        @variant="static"
      >
        <:option as |option|>
          <InboxLabel @inbox={{option.record}} @label={{option.label}} />
        </:option>
        <:selection as |option|>
          <InboxLabel @inbox={{option.record}} @label={{option.label}} />
        </:selection>
      </DSelect>
    {{else}}
      <DMenu
        @icon={{this.currentSelection.icon}}
        @identifier="messages-dropdown"
        @label={{this.currentSelection.name}}
        @onRegisterApi={{this.onRegisterApi}}
        @title={{i18n "user.messages.all"}}
        @triggerClass="btn-default"
      >
        <:trigger>
          {{#if this.currentSelection.showUnreadIcon}}
            {{dIcon "circle" class="d-icon-d-unread"}}
          {{/if}}
          {{dIcon "angle-down"}}
        </:trigger>
        <:content>
          <DDropdownMenu as |dropdown|>
            {{#each @content as |item|}}
              <dropdown.item>
                <DButton
                  class={{if
                    (eq this.currentSelection.name item.name)
                    "is-selected"
                  }}
                  @action={{this.openInbox item.id}}
                  @icon={{item.icon}}
                  @translatedLabel={{item.name}}
                >
                  {{#if item.showUnreadIcon}}
                    {{dIcon "circle" class="d-icon-d-unread"}}
                  {{/if}}
                </DButton>
              </dropdown.item>
            {{/each}}
          </DDropdownMenu>
        </:content>
      </DMenu>
    {{/if}}
  </template>
}
