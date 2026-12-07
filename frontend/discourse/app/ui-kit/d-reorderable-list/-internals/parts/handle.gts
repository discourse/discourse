import type { TOC } from "@ember/component/template-only";
import { fn } from "@ember/helper";
import type { ModifierLike } from "@glint/template";
import DButton from "discourse/ui-kit/d-button";
import { HANDLE_ICON } from "discourse/ui-kit/d-reorderable-list/-internals/constants";
import type { Row } from "discourse/ui-kit/d-reorderable-list/types";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

interface HandlePartSignature {
  Args: {
    /** The row this handle moves. */
    row: Row<unknown>;

    /** Opens the list's shared menu against this row. */
    onOpen: (key: string) => void;

    /** Whether the shared menu is currently open on this row. */
    isOpen: boolean;

    /** Registers the grip with its owning list. */
    register: ModifierLike<{ Element: HTMLElement }>;

    /** Adds touch dragging to a grip. */
    registerTouchDrag: ModifierLike<{ Element: HTMLElement }>;
  };
  Element: HTMLElement;
}

const MoveButton: TOC<{
  Element: HTMLElement;
  Args: Omit<HandlePartSignature["Args"], "registerTouchDrag">;
}> = <template>
  <DButton
    aria-describedby={{@row.descriptionId}}
    aria-haspopup={{if @row.hasMenu "menu"}}
    class={{dConcatClass
      "btn-flat d-reorderable-list__handle"
      (if @row.menuOnly "--menu-only")
    }}
    data-reorderable-handle-key={{@row.key}}
    data-reorderable-menu-remove={{if @row.removeInMenu "true"}}
    data-swipe-ignore
    ...attributes
    @action={{fn @onOpen @row.key}}
    @ariaExpanded={{if @row.hasMenu @isOpen}}
    @icon={{if
      @row.menuOnly
      (if @row.menuActions.length "ellipsis" "up-down")
      HANDLE_ICON
    }}
    @translatedAriaLabel={{@row.handleLabel}}
    @translatedTitle={{@row.handleLabel}}
    {{@register}}
  >
    <span class="sr-only" id={{@row.descriptionId}}>
      {{#if @row.menuActions.length}}
        {{i18n "reorder.actions_description"}}
      {{else}}
        {{if
          @row.hasMenu
          (i18n "reorder.handle_description")
          (i18n "reorder.handle_description_drag_only")
        }}
      {{/if}}
    </span>
  </DButton>
</template>;

const HandlePart: TOC<HandlePartSignature> = <template>
  {{#let
    (component
      MoveButton row=@row isOpen=@isOpen onOpen=@onOpen register=@register
    )
    as |Button|
  }}
    {{#if @row.menuOnly}}
      <Button ...attributes />
    {{else}}
      {{! A stable modifier keeps a held touch attached when the row data refreshes. }}
      <Button ...attributes {{@registerTouchDrag}} />
    {{/if}}
  {{/let}}
</template>;

export default HandlePart;
