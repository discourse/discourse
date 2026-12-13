import type { TemplateOnlyComponent } from "@ember/component/template-only";
import type { WithBoundArgs } from "@glint/template";
import DButton from "discourse/ui-kit/d-button";
import type Controller from "./controller.ts";
import registerSheetElement from "./register-sheet-element.ts";

type HeaderButton = WithBoundArgs<typeof DButton, "class">;
type DismissButton = WithBoundArgs<
  typeof DButton,
  "class" | "label" | "action"
>;

const Header: TemplateOnlyComponent<{
  Args: { sheet: Controller };
  Blocks: {
    left: [
      {
        Back: WithBoundArgs<typeof DButton, "class" | "label" | "icon">;
        Cancel: DismissButton;
        Close: DismissButton;
      },
    ];
    title: [];
    right: [HeaderButton];
  };
}> = <template>
  <div class="d-sheet-header">
    <div class="d-sheet-header__left">
      {{#if (has-block "left")}}
        {{yield
          (hash
            Back=(component
              DButton
              class="btn-transparent btn-primary"
              label="back"
              icon="chevron-left"
            )
            Cancel=(component
              DButton
              class="btn-transparent btn-primary"
              label="cancel"
              action=@sheet.requestDismiss
            )
            Close=(component
              DButton
              class="btn-transparent btn-primary"
              label="close"
              action=@sheet.requestDismiss
            )
          )
          to="left"
        }}
      {{/if}}
    </div>

    {{#if (has-block "title")}}
      <h2
        class="d-sheet-header__title"
        id={{@sheet.titleId}}
        {{registerSheetElement @sheet.registerTitle @sheet.unregisterTitle}}
      >
        {{yield to="title"}}
      </h2>
    {{else}}
      <div class="d-sheet-header__title"></div>
    {{/if}}

    <div class="d-sheet-header__right">
      {{#if (has-block "right")}}
        {{yield
          (component DButton class="btn-transparent btn-primary")
          to="right"
        }}
      {{/if}}
    </div>
  </div>
</template>;

export default Header;
