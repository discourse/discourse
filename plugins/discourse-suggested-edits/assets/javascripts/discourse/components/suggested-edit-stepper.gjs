import Component from "@glimmer/component";
import { action } from "@ember/object";
import { modifier } from "ember-modifier";
import { afterRender } from "discourse/lib/decorators";
import DButton from "discourse/ui-kit/d-button";
import DShortcut from "discourse/ui-kit/d-shortcut";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import SuggestedEditItemEditor from "./suggested-edit-item-editor.gjs";

/** The bar that shows the selected item of a full post review and acts on it. */
export default class SuggestedEditStepper extends Component {
  setup = modifier((element) => {
    this.#element = element;
    // Buttons act on Enter as it is pressed, so this has to come first.
    element.addEventListener("keydown", this.#ignoreHeldEnter, true);
    return () =>
      element.removeEventListener("keydown", this.#ignoreHeldEnter, true);
  });

  keepFocus = modifier((element, [, isEditing]) => {
    if (!isEditing) {
      this._restoreLostFocus();
    }
  });

  #element;
  #hadFocus = false;
  #returnToEdit = false;

  #ignoreHeldEnter = (event) => {
    if (
      event.repeat &&
      event.key === "Enter" &&
      !event.target.matches("textarea")
    ) {
      event.preventDefault();
      event.stopPropagation();
    }
  };

  get canUndo() {
    return this.args.canDecide && this.args.review.lastStepMessage;
  }

  @action
  accept(_, event) {
    this.#decide(event, this.args.review.accept);
  }

  @action
  reject(_, event) {
    this.#decide(event, this.args.review.reject);
  }

  @action
  edit(_, event) {
    this.#decide(event, this.args.review.startEdit);
  }

  @action
  lookThrough(_, event) {
    this.#decide(event, () => this.args.review.step(1));
  }

  @action
  async cancelEdit() {
    this.#returnToEdit = true;
    if (!(await this.args.review.cancelEdit())) {
      this.#returnToEdit = false;
    }
  }

  @action
  trackFocusIn() {
    this.#hadFocus = true;
  }

  @action
  trackFocusOut(event) {
    // Nothing receives focus when the focused element is removed.
    if (event.relatedTarget && !this.#element.contains(event.relatedTarget)) {
      this.#hadFocus = false;
    }
  }

  // The second click of a double click lands on the next item.
  #decide(event, decide) {
    if (!(event?.detail > 1)) {
      decide();
    }
  }

  @afterRender
  _restoreLostFocus() {
    if (!this.#hadFocus || document.activeElement !== document.body) {
      return;
    }

    const targets = [
      this.#returnToEdit && ".suggested-edit-stepper__edit",
      ".suggested-edit-stepper__accept",
      ".suggested-edit-stepper__title",
    ];
    this.#returnToEdit = false;
    targets
      .map((selector) => selector && this.#element.querySelector(selector))
      .find((element) => element && !element.disabled)
      ?.focus({ preventScroll: true });
  }

  <template>
    {{! The keys belong to the controls and text inside. }}
    {{! eslint-disable ember/template-no-invalid-interactive }}
    <section
      aria-label={{i18n
        "discourse_suggested_edits.review.full_post.stepper_label"
      }}
      class={{dConcatClass
        "suggested-edit-stepper"
        (if @review.isEditing "--editing")
        (unless @review.selectedItem "--complete")
        (if @review.away "is-away")
      }}
      ...attributes
      {{on "keydown" @review.handleShortcut}}
      {{on "focusin" this.trackFocusIn}}
      {{on "focusout" this.trackFocusOut}}
      {{this.setup}}
      {{this.keepFocus
        @review.selectedIndex
        @review.isEditing
        @review.lastStepMessage
      }}
    >
      {{#if @review.isEditing}}
        <SuggestedEditItemEditor
          @disabled={{@disabled}}
          @item={{@review.selectedItem}}
          @onCancel={{this.cancelEdit}}
          @review={{@review}}
        />
      {{else if @review.selectedItem}}
        {{#let @review.selectedItem as |item|}}
          <div class="suggested-edit-stepper__steps">
            <DShortcut @keys="k" as |shortcut|>
              <DButton
                aria-keyshortcuts={{shortcut.aria}}
                class="btn-flat suggested-edit-stepper__previous"
                @action={{fn @review.step -1}}
                @icon="chevron-up"
                @title="discourse_suggested_edits.review.full_post.previous"
              />
            </DShortcut>
            <DShortcut @keys="j" as |shortcut|>
              <DButton
                aria-keyshortcuts={{shortcut.aria}}
                class="btn-flat suggested-edit-stepper__next"
                @action={{fn @review.step 1}}
                @icon="chevron-down"
                @title="discourse_suggested_edits.review.full_post.next"
              />
            </DShortcut>
          </div>

          <button
            class="suggested-edit-stepper__position"
            title={{i18n
              "discourse_suggested_edits.review.full_post.show_item"
            }}
            type="button"
            {{on "click" @review.reveal}}
          >
            <span class="suggested-edit-badge --selected">{{item.number}}</span>
            {{#if @review.away}}
              <span class="suggested-edit-stepper__return">
                {{dIcon
                  (if (eq @review.away "above") "chevron-up" "chevron-down")
                }}
                {{i18n
                  "discourse_suggested_edits.review.full_post.return_to_item"
                  number=item.number
                }}
              </span>
            {{/if}}
          </button>

          <div class="suggested-edit-stepper__summary">
            <strong
              class="suggested-edit-stepper__title"
              tabindex="-1"
              title={{item.label}}
            >{{item.label}}</strong>
            <span class="suggested-edit-stepper__detail">
              {{#if item.status}}
                <span
                  class="suggested-edit-stepper__status"
                >{{item.statusLabel}}</span>
                {{#if @review.isComplete}}
                  <DButton
                    class="suggested-edit-stepper__finish"
                    @action={{@review.finish}}
                    @display="link"
                    @label="discourse_suggested_edits.review.full_post.back_to_finished"
                  />
                {{/if}}
              {{else if this.canUndo}}
                {{@review.lastStepMessage}}
                <DShortcut @keys="z" as |shortcut|>
                  <DButton
                    aria-keyshortcuts={{shortcut.aria}}
                    class="suggested-edit-stepper__undo"
                    @action={{@review.undo}}
                    @disabled={{@disabled}}
                    @display="link"
                    @label="discourse_suggested_edits.review.full_post.undo"
                  />
                </DShortcut>
              {{else}}
                {{i18n
                  "discourse_suggested_edits.review.full_post.position"
                  number=item.number
                  total=@review.items.length
                }}
              {{/if}}
            </span>
          </div>

          {{#if @canDecide}}
            <div class="suggested-edit-stepper__actions">
              <DShortcut @keys="r" as |shortcut|>
                <DButton
                  aria-keyshortcuts={{shortcut.aria}}
                  class="btn-default suggested-edit-stepper__reject"
                  @action={{this.reject}}
                  @ariaPressed={{eq item.status "rejected"}}
                  @disabled={{@disabled}}
                  @forwardEvent={{true}}
                  @icon="xmark"
                  @label="discourse_suggested_edits.review.reject"
                ><shortcut.Kbd /></DButton>
              </DShortcut>
              {{#if @canReword}}
                <DShortcut @keys="e" as |shortcut|>
                  <DButton
                    aria-keyshortcuts={{shortcut.aria}}
                    class="btn-default suggested-edit-stepper__edit"
                    @action={{this.edit}}
                    @disabled={{@disabled}}
                    @forwardEvent={{true}}
                    @icon="pencil"
                    @label="discourse_suggested_edits.review.edit"
                  ><shortcut.Kbd /></DButton>
                </DShortcut>
              {{/if}}
              <DShortcut @keys="a" as |shortcut|>
                <DButton
                  aria-keyshortcuts={{shortcut.aria}}
                  class="btn-default suggested-edit-stepper__accept"
                  @action={{this.accept}}
                  @ariaPressed={{eq item.status "accepted"}}
                  @disabled={{@disabled}}
                  @forwardEvent={{true}}
                  @icon="check"
                  @label="discourse_suggested_edits.review.accept"
                ><shortcut.Kbd /></DButton>
              </DShortcut>
            </div>
          {{/if}}
        {{/let}}
      {{else}}
        <span class="suggested-edit-badge --complete">{{dIcon "check"}}</span>
        <div class="suggested-edit-stepper__summary">
          <strong class="suggested-edit-stepper__title" tabindex="-1">{{i18n
              "discourse_suggested_edits.review.full_post.complete"
            }}</strong>
          <span class="suggested-edit-stepper__detail">
            {{#let @review.counts as |counts|}}
              {{i18n
                "discourse_suggested_edits.review.full_post.complete_counts"
                accepted=counts.accepted
                rejected=counts.rejected
              }}
              {{#unless counts.accepted}}
                {{i18n
                  "discourse_suggested_edits.review.full_post.nothing_to_apply"
                }}
              {{/unless}}
            {{/let}}
          </span>
        </div>
        <div class="suggested-edit-stepper__actions">
          {{#if this.canUndo}}
            <DShortcut @keys="z" as |shortcut|>
              <DButton
                aria-keyshortcuts={{shortcut.aria}}
                class="btn-default suggested-edit-stepper__undo"
                @action={{@review.undo}}
                @disabled={{@disabled}}
                @label="discourse_suggested_edits.review.full_post.undo"
              />
            </DShortcut>
          {{/if}}
          <DButton
            class="btn-default suggested-edit-stepper__look-through"
            @action={{this.lookThrough}}
            @forwardEvent={{true}}
            @label="discourse_suggested_edits.review.full_post.look_through"
          />
        </div>
      {{/if}}
    </section>
  </template>
}
