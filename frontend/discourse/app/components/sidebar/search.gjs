import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import DShortcut from "discourse/ui-kit/d-shortcut";
import { i18n } from "discourse-i18n";

export default class Search extends Component {
  @service sidebarState;

  get shouldDisplay() {
    return this.sidebarState.currentPanel.searchable;
  }

  get shortcutKeys() {
    return this.sidebarState.currentPanel.searchShortcut ?? "mod+/";
  }

  @action
  onClick(event) {
    event?.preventDefault();
    return this.sidebarState.currentPanel.onSearchClick;
  }

  <template>
    {{#if this.shouldDisplay}}
      <div class="sidebar-search">
        <div class="sidebar-search__input-container">
          <DButton
            class="btn-transparent sidebar-search__icon"
            @action={{this.onClick}}
            @icon="magnifying-glass"
          />
          <DShortcut @keys={{this.shortcutKeys}} as |shortcut|>
            {{! eslint-disable ember/template-no-pointer-down-event-binding }}
            <input
              aria-keyshortcuts={{shortcut.aria}}
              class="sidebar-search__input"
              enterkeyhint="done"
              placeholder={{i18n "sidebar.search"}}
              type="text"
              {{on "mousedown" this.onClick}}
            />
            <shortcut.Kbd class="sidebar-search__shortcut-hint" />
          </DShortcut>
        </div>
      </div>
    {{/if}}
  </template>
}
