import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { trustHTML } from "@ember/template";
import { convertIconClass } from "discourse/lib/icon-library";
import { escapeExpression } from "discourse/lib/utilities";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";

interface DAvatarFlairSignature {
  Args: {
    /** The name of the flair, used in its class and as its title. */
    flairName?: string;

    /** The ID of an icon, or the URL of an image when it contains a slash. */
    flairUrl?: string;

    /** The background color, as hex digits without the `#`. */
    flairBgColor?: string;

    /** The icon color, as hex digits without the `#`. */
    flairColor?: string;
  };

  Element: HTMLDivElement;
}

export default class DAvatarFlair extends Component<DAvatarFlairSignature> {
  get icon() {
    // The template reads this only when `isIcon`, so the URL is set.
    return convertIconClass(this.args.flairUrl ?? "");
  }

  get isIcon() {
    return (
      this.args.flairUrl &&
      !this.args.flairUrl.includes("/") &&
      /^(?:[\w.-]+|(?:far|fab|fas) fa-[\w.-]+)$/.test(this.args.flairUrl) &&
      /^[\w.-]+$/.test(this.icon)
    );
  }

  get style() {
    const css = [];

    if (
      this.args.flairUrl?.includes("/") &&
      !/["'();\\\s]/.test(this.args.flairUrl)
    ) {
      css.push(
        "background-image: url(" + escapeExpression(this.args.flairUrl) + ")"
      );
    }

    if (
      this.args.flairBgColor &&
      /^(?:[\da-fA-F]{3}|[\da-fA-F]{4}|[\da-fA-F]{6}|[\da-fA-F]{8})$/.test(
        this.args.flairBgColor
      )
    ) {
      css.push("background-color: #" + this.args.flairBgColor);
    }

    if (
      this.args.flairColor &&
      /^(?:[\da-fA-F]{3}|[\da-fA-F]{4}|[\da-fA-F]{6}|[\da-fA-F]{8})$/.test(
        this.args.flairColor
      )
    ) {
      css.push("color: #" + this.args.flairColor);
    }

    return css.length > 0 ? trustHTML(css.join("; ")) : null;
  }

  get title() {
    return this.args.flairName;
  }

  <template>
    <div
      class={{dConcatClass
        "avatar-flair"
        (concat "avatar-flair-" @flairName)
        (if @flairBgColor "rounded")
        (unless this.isIcon "avatar-flair-image")
      }}
      style={{this.style}}
      title={{this.title}}
      ...attributes
    >
      {{#if this.isIcon}}
        {{dIcon this.icon}}
      {{/if}}
    </div>
  </template>
}
