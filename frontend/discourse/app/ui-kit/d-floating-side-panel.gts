import Component from "@glimmer/component";
import type { TOC } from "@ember/component/template-only";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import EscapeLayer from "discourse/lib/-internals/escape-layer";
import { animateClosing } from "discourse/lib/animation-utils";
import { isTesting } from "discourse/lib/environment";
import type Site from "discourse/models/site";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dUniqueId from "discourse/ui-kit/helpers/d-unique-id";
import dCloseOnClickOutside from "discourse/ui-kit/modifiers/d-close-on-click-outside";

// These render outside the panel, even when opened from inside it.
const OVERLAYS =
  ".modal-container, #dialog-holder, .fk-d-menu, .fk-d-menu-modal, .fk-d-tooltip__content";

let closeOpenPanel: (() => void) | null = null;

interface SectionSignature {
  Element: HTMLDivElement;
  Blocks: { default: [] };
}

const Body: TOC<SectionSignature> = <template>
  <div class="d-floating-side-panel__body" ...attributes>{{yield}}</div>
</template>;

const Footer: TOC<SectionSignature> = <template>
  <div class="d-floating-side-panel__footer" ...attributes>{{yield}}</div>
</template>;

interface DFloatingSidePanelSignature {
  Element: HTMLDivElement | HTMLFormElement;

  Args: {
    /** The panel's title, already translated. It also names the panel for assistive technology. */
    title: string;

    /** A short line under the title, such as a date or a source, already translated. */
    byline?: string;

    /**
     * Called when the user closes the panel. The panel does not hide itself:
     * stop rendering it in response.
     */
    onClose: () => void;

    /**
     * Desktop only. Whether a click on the page also closes the panel. The click
     * still reaches what was clicked. Defaults to `false`.
     */
    closeOnClickOutside?: boolean;

    /**
     * Whether the panel fills the height of the page, flush with its edge. By
     * default it is a card, as tall as its content, with a gap around it. On
     * mobile, whether the modal is always as tall as a modal can be.
     */
    fullHeight?: boolean;
  };

  Blocks: {
    default: [
      panel: {
        /** The panel's content. It scrolls when it is taller than the panel. */
        Body: typeof Body;

        /** Optional content that stays visible under the body. */
        Footer: typeof Footer;
      },
    ];
  };
}

/**
 * On desktop, a panel that floats over the inline end of the page and leaves the
 * page usable. On mobile, a regular `DModal`, which blocks the page.
 *
 * It is for showing information, so keep interaction light. Use `DModal` when
 * the user has to deal with the content first. On desktop, menus opened from
 * inside it appear behind it. Only one panel is open at a time.
 *
 * ```gjs
 * {{#if this.isOpen}}
 *   <DFloatingSidePanel
 *     @closeOnClickOutside={{true}}
 *     @onClose={{this.close}}
 *     @title={{i18n "my_feature.title"}}
 *     as |panel|
 *   >
 *     <panel.Body>{{this.content}}</panel.Body>
 *   </DFloatingSidePanel>
 * {{/if}}
 * ```
 */
export default class DFloatingSidePanel extends Component<DFloatingSidePanelSignature> {
  @service declare site: Site;

  titleId = dUniqueId();

  setup = modifier((element: HTMLElement) => {
    this.#element = element;

    if (closeOpenPanel !== this.close) {
      closeOpenPanel?.();
    }
    closeOpenPanel = this.close;

    if (this.site.desktopView) {
      if (!element.contains(document.activeElement)) {
        element.focus({ preventScroll: true });
      }
      document.addEventListener("keydown", this.closeOnEscape);
    }

    return () => {
      document.removeEventListener("keydown", this.closeOnEscape);

      if (closeOpenPanel === this.close) {
        closeOpenPanel = null;
      }

      const focusMovedElsewhere =
        document.activeElement !== document.body &&
        !element.contains(document.activeElement);

      if (
        !focusMovedElsewhere &&
        this.#previouslyFocused instanceof HTMLElement &&
        this.#previouslyFocused.isConnected
      ) {
        this.#previouslyFocused.focus({ preventScroll: true });
      }
    };
  });

  #closing = false;
  #element?: HTMLElement;
  // Read before the content renders, since the content can take focus itself.
  #previouslyFocused = document.activeElement;
  // Focus falls back to the body when the focused control is removed.
  #escapeLayer = new EscapeLayer(
    this,
    () =>
      document.activeElement === document.body ||
      !!this.#element?.contains(document.activeElement)
  );

  @action
  async close() {
    if (this.#closing) {
      return;
    }

    this.#closing = true;
    await animateClosing(this.#element, "--closing");
    this.#closing = false;

    if (!this.isDestroying) {
      this.args.onClose();
    }
  }

  @action
  closeSheet() {
    this.args.onClose();
  }

  @action
  closeOnOutsideClick(event: MouseEvent | PointerEvent) {
    if (
      this.args.closeOnClickOutside &&
      !(event.target as Element | null)?.closest(OVERLAYS)
    ) {
      this.close();
    }
  }

  @action
  closeOnEscape(event: KeyboardEvent) {
    if (event.isComposing || event.keyCode === 229) {
      return;
    }

    if (
      event.key === "Escape" &&
      !event.defaultPrevented &&
      this.#escapeLayer.isTop(event)
    ) {
      event.stopPropagation();
      this.close();
    }
  }

  <template>
    {{#if this.site.mobileView}}
      <DModal
        class={{dConcatClass
          "d-floating-side-panel-modal"
          (if @fullHeight "--full-height")
        }}
        ...attributes
        @closeModal={{this.closeSheet}}
        @inline={{(isTesting)}}
        @subtitle={{@byline}}
        @title={{@title}}
        {{this.setup}}
      >
        <:body>
          {{yield (hash Body=Body Footer=Footer)}}
        </:body>
      </DModal>
    {{else}}
      <div
        aria-labelledby={{this.titleId}}
        class={{dConcatClass
          "d-floating-side-panel"
          (if @fullHeight "--full-height")
        }}
        role="dialog"
        tabindex="-1"
        ...attributes
        {{this.setup}}
        {{dCloseOnClickOutside this.closeOnOutsideClick (hash event="click")}}
      >
        <div class="d-floating-side-panel__header">
          <div class="d-floating-side-panel__heading">
            <h2
              class="d-floating-side-panel__title"
              id={{this.titleId}}
            >{{@title}}</h2>
            {{#if @byline}}
              <div class="d-floating-side-panel__byline">{{@byline}}</div>
            {{/if}}
          </div>
          <DButton
            class="btn-transparent d-floating-side-panel__close"
            @action={{this.close}}
            @icon="xmark"
            @title="close"
          />
        </div>
        {{yield (hash Body=Body Footer=Footer)}}
      </div>
    {{/if}}
  </template>
}
