import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import {
  isValidIpAddress,
  MAX_IP_ENTRIES,
  splitIpEntries,
  validateIpList,
} from "discourse/admin/lib/ip-address-list";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dUniqueId from "discourse/ui-kit/helpers/d-unique-id";
import { i18n } from "discourse-i18n";

export default class IpAddressList extends Component {
  countId = dUniqueId();

  errorId = dUniqueId();
  @tracked _pending;

  // The last, uncommitted address must participate in validation and Save.
  // Discard the draft if the parent resets or replaces the field.
  get pending() {
    if (this._pending?.value === this.args.value.join("|")) {
      return this._pending;
    }
  }

  get chips() {
    return this.pending?.chips ?? this.args.value;
  }

  get overLimit() {
    return this.args.value.length > MAX_IP_ENTRIES;
  }

  get error() {
    if (this.pending?.editing && !this.overLimit) {
      return;
    }
    return validateIpList(this.args.value);
  }

  get showError() {
    return this.args.showInlineError !== false && this.error;
  }

  get describedBy() {
    return [
      this.countId,
      this.args.ariaDescribedby,
      this.showError && this.errorId,
    ]
      .filter(Boolean)
      .join(" ");
  }

  @action
  onInput(event) {
    const text = event.target.value;
    this.#update(this.chips, text, !/[,|\s]$/.test(text));
  }

  @action
  onPaste(event) {
    const text = event.clipboardData?.getData("text");
    if (text && /[,|\s]/.test(text)) {
      // Read newlines before a single-line input strips them.
      event.preventDefault();
      const input = event.currentTarget;
      this.#update(
        this.chips,
        input.value.slice(0, input.selectionStart) +
          text +
          input.value.slice(input.selectionEnd)
      );
    }
  }

  @action
  onKeyDown(event) {
    if (event.isComposing) {
      return;
    }
    const text = event.currentTarget.value;
    if (["Enter", ",", "|", " "].includes(event.key) && text) {
      event.preventDefault();
      this.#update(this.chips, text);
    } else if (
      event.key === "Backspace" &&
      !text &&
      !event.repeat &&
      this.chips.length
    ) {
      event.preventDefault();
      this.removeAt(this.chips.length - 1);
    }
  }

  @action
  onBlur(event) {
    const input = event.currentTarget;
    // Removing a focused field also fires blur during template teardown.
    queueMicrotask(() => {
      if (input.isConnected && this.pending?.editing) {
        this.#update(this.chips, input.value);
      }
    });
  }

  @action
  removeAt(index) {
    this.#update(
      this.chips.filter((_, i) => i !== index),
      this.pending?.text ?? ""
    );
    document.getElementById(this.args.id)?.focus();
  }

  #update(chips, text, editing = false) {
    const seen = new Set();
    const unique = (entry) => {
      const key = entry.toLowerCase();
      if (seen.has(key)) {
        return false;
      }
      seen.add(key);
      return true;
    };

    const committed = chips.filter(unique);
    const remaining = [];
    for (const entry of splitIpEntries(text).filter(unique)) {
      if (
        !editing &&
        committed.length < MAX_IP_ENTRIES &&
        isValidIpAddress(entry)
      ) {
        committed.push(entry);
      } else {
        remaining.push(entry);
      }
    }

    const next = [...committed, ...remaining];
    if (!editing) {
      text = remaining.join(", ");
    }
    const value = next.join("|");
    this._pending = text ? { chips: committed, text, value, editing } : null;
    if (value !== this.args.value.join("|")) {
      this.args.onChange(next);
    }
  }

  <template>
    <div class="ip-address-list" ...attributes>
      <div
        class={{dConcatClass
          "ip-address-list__control"
          (if this.error "--invalid")
        }}
      >
        {{#if this.chips.length}}
          <ul
            aria-label={{i18n "admin.site_settings.ip_address_list.list_label"}}
            class="ip-address-list__items"
          >
            {{#each this.chips as |entry index|}}
              <li
                class={{dConcatClass
                  "ip-address-list__item"
                  (unless (isValidIpAddress entry) "--invalid")
                }}
              >
                <span class="ip-address-list__item-value">{{entry}}</span>
                <DButton
                  class="ip-address-list__remove btn-flat"
                  @action={{fn this.removeAt index}}
                  @disabled={{@disabled}}
                  @icon="xmark"
                  @translatedAriaLabel={{i18n
                    "admin.site_settings.ip_address_list.remove_entry"
                    entry=entry
                  }}
                />
              </li>
            {{/each}}
          </ul>
        {{/if}}
        <input
          aria-describedby={{this.describedBy}}
          aria-invalid={{if this.error "true"}}
          autocapitalize="off"
          autocomplete="off"
          class="ip-address-list__input"
          disabled={{@disabled}}
          id={{@id}}
          placeholder={{unless
            this.chips.length
            (i18n "admin.site_settings.ip_address_list.placeholder")
          }}
          spellcheck="false"
          type="text"
          value={{this.pending.text}}
          {{on "input" this.onInput}}
          {{on "keydown" this.onKeyDown}}
          {{on "paste" this.onPaste}}
          {{on "blur" this.onBlur}}
        />
      </div>
      <div class="ip-address-list__footer">
        {{#if this.showError}}
          <span
            class="ip-address-list__error"
            id={{this.errorId}}
            role="alert"
          >{{this.error}}</span>
        {{/if}}
        <span
          class={{dConcatClass
            "ip-address-list__count"
            (if this.overLimit "--over-limit")
          }}
          id={{this.countId}}
        >
          {{i18n
            "admin.site_settings.ip_address_list.count"
            count=@value.length
            max=MAX_IP_ENTRIES
          }}
        </span>
      </div>
    </div>
  </template>
}
