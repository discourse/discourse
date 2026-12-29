import Component from "@glimmer/component";
import type { TrustedHTML } from "@ember/template";
import type { AnnouncementType } from "discourse/services/a11y";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dAnnounce from "discourse/ui-kit/modifiers/d-announce";

const FLASH_TYPES = ["success", "error", "warning", "info"] as const;

export type FlashType = (typeof FLASH_TYPES)[number];

/** How a screen reader announces a flash message when shown. */
export type FlashAnnounce = AnnouncementType | boolean;

interface DFlashMessageSignature {
  Args: {
    /**
     * Whether and how a screen reader announces the message when shown:
     * `false` (default) stays silent, `true` announces errors and untyped
     * messages assertively and other types politely, and `"assertive"` or
     * `"polite"` sets the priority directly.
     */
    announce?: FlashAnnounce;

    /**
     * Changing this value re-announces the current message even when its text
     * has not changed.
     */
    announceKey?: unknown;

    /** The message to display. Accepts a plain string or trusted HTML. */
    flash?: string | TrustedHTML;

    /** The severity of the message. */
    type?: FlashType;
  };

  Element: HTMLDivElement;
}

export default class DFlashMessage extends Component<DFlashMessageSignature> {
  get announcePriority(): AnnouncementType {
    const { announce, type } = this.args;
    if (announce === "assertive" || announce === "polite") {
      return announce;
    }

    return !type || type === "error" ? "assertive" : "polite";
  }

  get flashClass() {
    if (this.args.type && !FLASH_TYPES.includes(this.args.type)) {
      throw `@type must be one of ${FLASH_TYPES.join(", ")}`;
    }
    return this.args.type ? `alert-${this.args.type}` : null;
  }

  get shouldAnnounce(): boolean {
    return Boolean(this.args.announce);
  }

  <template>
    {{#if @flash}}
      <div
        class={{dConcatClass "alert" this.flashClass}}
        ...attributes
        {{dAnnounce
          enabled=this.shouldAnnounce
          key=@announceKey
          priority=this.announcePriority
          watch=@flash
        }}
      >
        {{~@flash~}}
      </div>
    {{/if}}
  </template>
}
