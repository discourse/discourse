import Component from "@glimmer/component";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import type ComposerService from "discourse/services/composer";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";

interface DPopupInputTipSignature {
  Args: {
    /** The validation result to show. */
    validation?: {
      /** Whether the validation failed. */
      failed?: boolean;

      /** The message explaining the result, as HTML. */
      reason?: string | null;

      /** When the result was last shown, as a timestamp. Without it, the tip is hidden. */
      lastShownAt?: number | null;
    } | null;
  };

  Element: HTMLAnchorElement;
}

/** A tip that pops up next to a composer input to explain why its validation failed. */
export default class DPopupInputTip extends Component<DPopupInputTipSignature> {
  @service declare composer: ComposerService;

  get tipReason() {
    const reason = this.args.validation?.reason;
    return reason ? trustHTML(`${reason}`) : null;
  }

  get bad() {
    return this.args.validation?.failed;
  }

  get lastShownAt() {
    return this.args.validation?.lastShownAt;
  }

  get good() {
    return !this.bad;
  }

  get role() {
    if (this.bad) {
      return "alert";
    }
  }

  get ariaLabel() {
    return this.args.validation?.reason?.replace(/(<([^>]+)>)/gi, "");
  }

  @action
  dismiss(event: Event) {
    this.composer.clearLastValidatedAt();
    (
      (event.currentTarget as HTMLElement)
        .previousElementSibling as HTMLElement | null
    )?.focus();
  }

  @action
  keyDown(event: KeyboardEvent) {
    if (event.key === "Enter") {
      this.dismiss(event);
    }
  }

  <template>
    <a
      aria-label={{this.ariaLabel}}
      class={{dConcatClass
        "popup-tip"
        (if this.good "good")
        (if this.bad "bad")
        (unless this.lastShownAt "hide")
      }}
      role={{this.role}}
      tabindex="0"
      ...attributes
      {{on "click" this.dismiss}}
      {{on "keydown" this.keyDown}}
    >{{this.tipReason}} {{dIcon "circle-xmark"}}</a>
  </template>
}
