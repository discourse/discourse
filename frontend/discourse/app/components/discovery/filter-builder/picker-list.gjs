import { concat } from "@ember/helper";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dRovingFocus from "discourse/ui-kit/modifiers/d-roving-focus";

function activateOption(option, event) {
  event.stopPropagation();
  option.click();
}

export default <template>
  <DDropdownMenu
    aria-label={{@label}}
    id={{concat @inputId "-options"}}
    ...attributes
    {{dRovingFocus
      focusStrategy="active-descendant"
      controllerElement=(concat "#" @inputId)
      itemSelector="[role=option]"
      activeClass="--selected"
      entryFocus=@entryFocus
      itemsKey=@items
      resetKey=@query
      wrap=true
      onActivate=activateOption
    }}
    as |dropdown|
  >
    {{yield dropdown}}
  </DDropdownMenu>
</template>
