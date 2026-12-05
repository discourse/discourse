import Component from "@glimmer/component";
import type { TOC } from "@ember/component/template-only";
import { hash } from "@ember/helper";
import type { WithBoundArgs } from "@glint/template";
import curryComponent from "ember-curry-component";
import DMenu, {
  DMenuComponentArgs,
  DMenuSignature,
} from "discourse/float-kit/components/d-menu";
import DButton, { DButtonSignature } from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

/** Arguments the group supplies to a half, which must not reach `DButton`/`DMenu`. */
const GROUP_ARGS = ["hasMenu", "btnTypeClass"];

/**
 * Forwards the arguments through getters, so a half curries them once and still
 * tracks each value. Copying the values would re-curry on every change, which
 * rebuilds the element and closes an open menu.
 */
function forwardedArgs(args: object): Record<string, unknown> {
  const forwarded: Record<string, unknown> = {};

  Object.keys(args)
    .filter((name) => !GROUP_ARGS.includes(name))
    .forEach((name) =>
      Object.defineProperty(forwarded, name, {
        enumerable: true,
        get: () => (args as Record<string, unknown>)[name],
      })
    );

  return forwarded;
}

interface GroupArgs {
  /** A `btn-*` class applied to both halves, so a call site states the variant once. */
  btnTypeClass?: string;
}

interface ButtonSignature {
  Element: HTMLButtonElement | HTMLAnchorElement;
  Args: DButtonSignature["Args"] & GroupArgs;
  Blocks: { default: [] };
}

interface MenuSignature {
  Element: HTMLElement;
  Args: DMenuSignature["Args"] &
    GroupArgs & {
      /** Curried in by the group; the menu renders only when it is true. */
      hasMenu?: boolean;
    };
  /** The menu's own API, forwarded so content can close the menu it sits in. */
  Blocks: { default: [DMenuComponentArgs] };
}

class Button extends Component<ButtonSignature> {
  buttonArgs = forwardedArgs(this.args);

  <template>
    {{#let (curryComponent DButton this.buttonArgs) as |CurriedComponent|}}
      {{! A per-half class arrives as a splatted attribute, which Glimmer appends
          to this one rather than replacing it, so a call site can add to the
          group's variant without restating it. }}
      <CurriedComponent
        class={{dConcatClass "d-combo-button-button" @btnTypeClass}}
        ...attributes
      >
        {{yield}}
      </CurriedComponent>
    {{/let}}
  </template>
}

class Menu extends Component<MenuSignature> {
  menuArgs = forwardedArgs(this.args);

  <template>
    {{#if @hasMenu}}
      {{#let (curryComponent DMenu this.menuArgs) as |CurriedComponent|}}
        {{! The trigger sits at the group's trailing edge, so the float aligns
            there. Both defaults are written as fallbacks because invocation-site
            arguments beat curried ones, which would otherwise make them
            overrides. }}
        <CurriedComponent
          class={{dConcatClass "d-combo-button-menu" @btnTypeClass}}
          ...attributes
          @icon={{or @icon "chevron-down"}}
          @placement={{or @placement "bottom-end"}}
        >
          <:content as |menu|>
            {{yield menu}}
          </:content>
        </CurriedComponent>
      {{/let}}
    {{/if}}
  </template>
}

/** The two halves yielded to the block, pre-bound to the group's own arguments. */
export interface DComboButtonParts {
  Button: WithBoundArgs<typeof Button, "btnTypeClass">;
  Menu: WithBoundArgs<typeof Menu, "hasMenu" | "btnTypeClass">;
}

interface DComboButtonSignature {
  Element: HTMLDivElement;
  Args: GroupArgs & {
    /**
     * Whether the group has a menu. Decides both whether `combo.Menu` renders and
     * whether `--has-menu` is published, so the two can never disagree.
     */
    hasMenu?: boolean;
  };
  Blocks: { default: [DComboButtonParts] };
}

/**
 * A button paired with an optional dropdown menu, rendered as one joined control.
 *
 * Pass `@hasMenu` rather than adding `--has-menu` by hand: the group publishes
 * that class itself and uses the same flag to decide whether the menu renders.
 *
 * `combo.Menu` yields the menu's own API, so an item can close the menu it sits
 * in without the call site registering the instance separately.
 *
 * @example
 * ```gjs
 * <DComboButton @hasMenu={{this.hasDrafts}} @btnTypeClass="btn-default" as |combo|>
 *   <combo.Button @label="topic.create" @action={{this.createTopic}} />
 *   <combo.Menu @identifier="drafts" as |menu|>
 *     <DDropdownMenu as |dropdown|>
 *       <dropdown.item>
 *         <DButton @action={{fn this.openDraft menu.close}} @label="drafts.open" />
 *       </dropdown.item>
 *     </DDropdownMenu>
 *   </combo.Menu>
 * </DComboButton>
 * ```
 */
const DComboButton: TOC<DComboButtonSignature> = <template>
  {{! Themes select this modifier class, so it stays published even where core
      stops depending on it. }}
  <div
    class={{dConcatClass "d-combo-button" (if @hasMenu "--has-menu")}}
    role="group"
    ...attributes
  >
    {{yield
      (hash
        Button=(component Button btnTypeClass=@btnTypeClass)
        Menu=(component Menu hasMenu=@hasMenu btnTypeClass=@btnTypeClass)
      )
    }}
  </div>
</template>;

export default DComboButton;
