import Component from "@glimmer/component";
import { array, fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DShortcut from "discourse/ui-kit/d-shortcut";
import DToggleSwitch from "discourse/ui-kit/d-toggle-switch";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

export default class ChatComposerDropdown extends Component {
  get actionButtons() {
    return this.args.buttons.filter((button) => !this.#isToggle(button));
  }

  get toggleButtons() {
    return this.args.buttons.filter((button) => this.#isToggle(button));
  }

  @action
  async onButtonClick(button, closeFn) {
    // Safari requires file input clicks to happen synchronously
    // within the user gesture event chain. Using await breaks this
    // chain and prevents the file picker from opening.
    // See: https://webkit.org/blog/13862/the-user-activation-api/
    if (button.synchronous) {
      closeFn();
      button.action();
    } else {
      await closeFn();
      await button.action();
    }
  }

  @action
  onToggleClick(button, event) {
    // the switch's label forwards this click to its button, which
    // arrives here as a second click
    if (
      event.target.closest(".d-toggle-switch__label") &&
      !event.target.matches(".d-toggle-switch__checkbox")
    ) {
      return;
    }

    // stays open so the switch visibly flips
    button.action();
  }

  @action
  doubleClick(event) {
    event.preventDefault();

    const uploadButton = this.args.buttons.filter(
      (button) => button.id === "chat-upload-btn" && !button.disabled
    )[0];

    uploadButton?.action?.();
  }

  #isToggle(button) {
    return typeof button.toggled === "boolean";
  }

  <template>
    {{#if @buttons.length}}
      <DMenu
        class={{dConcatClass
          "chat-composer-dropdown__trigger-btn"
          "btn-flat"
          (if @hasActivePanel "has-active-panel")
        }}
        ...attributes
        @arrow={{true}}
        @disabled={{@isDisabled}}
        @icon="plus"
        @identifier="chat-composer-dropdown__menu"
        @modalForMobile={{true}}
        @placements={{array "top" "bottom"}}
        @title={{i18n "chat.composer.toggle_toolbar"}}
        {{on "dblclick" this.doubleClick}}
        as |menu|
      >
        <ul class="chat-composer-dropdown__list">
          {{#each this.actionButtons as |button|}}
            <li class={{dConcatClass "chat-composer-dropdown__item" button.id}}>
              <DButton
                class={{dConcatClass
                  "chat-composer-dropdown__action-btn"
                  "btn-transparent"
                  button.id
                }}
                @action={{fn this.onButtonClick button menu.close}}
                @icon={{button.icon}}
                @translatedLabel={{button.translatedLabel}}
              />
            </li>
          {{/each}}
          {{#each this.toggleButtons as |button|}}
            <li
              class={{dConcatClass
                "chat-composer-dropdown__item"
                "--toggle"
                button.id
              }}
            >
              {{! eslint-disable-next-line ember/template-no-invalid-interactive }}
              <div
                class={{dConcatClass
                  "chat-composer-dropdown__toggle"
                  "btn"
                  "btn-transparent"
                  button.id
                }}
                {{on "click" (fn this.onToggleClick button)}}
              >
                <DShortcut @keys={{button.shortcut}} as |shortcut|>
                  <DToggleSwitch
                    aria-keyshortcuts={{shortcut.aria}}
                    aria-label={{button.translatedLabel}}
                    @state={{button.toggled}}
                  />
                  <span class="chat-composer-dropdown__toggle-label">
                    {{button.translatedLabel}}
                  </span>
                  <shortcut.Kbd class="chat-composer-dropdown__shortcut" />
                </DShortcut>
              </div>
            </li>
          {{/each}}
        </ul>
      </DMenu>
    {{/if}}
  </template>
}
