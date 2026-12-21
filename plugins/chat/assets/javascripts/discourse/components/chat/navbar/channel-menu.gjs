import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import { chatChannelNavbarActions } from "discourse/plugins/chat/discourse/lib/chat-channel-navbar-actions";

export default class ChatNavbarChannelMenu extends Component {
  @service chatStateManager;
  @service currentUser;
  @service router;

  get showActions() {
    return this.currentUser && !this.chatStateManager.isDrawerCollapsed;
  }

  get items() {
    const channel = this.args.channel;

    return [
      {
        id: "search",
        icon: "discourse-chat-search",
        label: "chat.search.short_title",
        displayed: () => this.args.canSearchChat,
        active: () => this.args.isFiltering,
        action: () => this.args.onToggleFilter(),
      },
      {
        id: "pins",
        icon: "thumbtack",
        label: "chat.pinned_messages.title",
        displayed: () => channel.hasPinnedMessages,
        active: () => this.chatStateManager.isPinnedMessagesPaneOpen,
        action: () =>
          this.router.transitionTo(
            this.chatStateManager.isPinnedMessagesPaneOpen
              ? "chat.channel"
              : "chat.channel.pins",
            ...channel.routeModels
          ),
      },
      ...chatChannelNavbarActions(),
    ]
      .filter((item) => !item.displayed || item.displayed(channel))
      .map((item) => ({ ...item, isActive: item.active?.(channel) }));
  }

  get singleItem() {
    return this.items.length === 1 ? this.items[0] : null;
  }

  @action
  trigger(item, closeMenu) {
    closeMenu?.();
    item.action(this.args.channel);
  }

  <template>
    {{#if this.showActions}}
      {{#if this.singleItem}}
        <DButton
          class={{dConcatClass
            "btn-transparent c-navbar__channel-action"
            (concat "c-navbar__" this.singleItem.id "-btn")
            (if this.singleItem.isActive "--active")
          }}
          @action={{fn this.trigger this.singleItem}}
          @icon={{this.singleItem.icon}}
          @title={{this.singleItem.label}}
        />
      {{else if this.items.length}}
        <DMenu
          class="btn-transparent c-navbar__channel-menu-trigger"
          @icon="ellipsis-vertical"
          @identifier="chat-channel-navbar-menu"
          @modalForMobile={{true}}
          @title={{i18n "chat.channel_menu.title"}}
          as |menu|
        >
          <DDropdownMenu class="c-navbar__channel-menu" as |dropdown|>
            {{#each this.items key="id" as |item|}}
              <dropdown.item>
                <DButton
                  class={{dConcatClass
                    "btn-transparent c-navbar__channel-action"
                    (concat "c-navbar__" item.id "-btn")
                    (if item.isActive "--active")
                  }}
                  @action={{fn this.trigger item menu.close}}
                  @icon={{item.icon}}
                  @label={{item.label}}
                />
              </dropdown.item>
            {{/each}}
          </DDropdownMenu>
        </DMenu>
      {{/if}}
    {{/if}}
  </template>
}
