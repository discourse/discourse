import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import { i18n } from "discourse-i18n";

export default class SuggestedEditsReviewFooter extends Component {
  @service capabilities;

  get isCompact() {
    return !this.capabilities.viewport.sm;
  }

  get remaining() {
    return this.args.counts?.remaining;
  }

  get canAcceptMore() {
    return this.remaining !== 0;
  }

  get remainingLabel() {
    return i18n("discourse_suggested_edits.review.remaining", {
      count: this.remaining,
    });
  }

  get acceptAllLabel() {
    const { counts } = this.args;
    return counts && counts.remaining < counts.total
      ? "discourse_suggested_edits.review.accept_remaining"
      : "discourse_suggested_edits.review.accept_all";
  }

  get applyLabel() {
    const count = this.args.counts?.applicable;
    return count
      ? i18n("discourse_suggested_edits.review.apply_changes", { count })
      : i18n("discourse_suggested_edits.review.apply");
  }

  @action
  async closeMenuAnd(menu, run) {
    await menu.close();
    run();
  }

  <template>
    <div class="suggested-edits-review-footer" ...attributes>
      {{#if this.isCompact}}
        <DMenu
          @ariaLabel={{i18n "discourse_suggested_edits.review.more_actions"}}
          @icon="ellipsis"
          @identifier="suggested-edits-more-actions"
          @title={{i18n "discourse_suggested_edits.review.more_actions"}}
          @triggerClass="btn-default suggested-edits-review-footer__more"
        >
          <:content as |menu|>
            <DDropdownMenu as |dropdown|>
              {{#if this.canAcceptMore}}
                <dropdown.item>
                  <DButton
                    class="btn-transparent suggested-edits-review-footer__accept-all"
                    @action={{fn this.closeMenuAnd menu @onAcceptAll}}
                    @disabled={{@acceptAllDisabled}}
                    @icon="check"
                    @label={{this.acceptAllLabel}}
                  />
                </dropdown.item>
              {{/if}}
              <dropdown.item>
                <DButton
                  class="btn-transparent --danger suggested-edits-review-footer__discard"
                  @action={{fn this.closeMenuAnd menu @onDiscard}}
                  @disabled={{@discardDisabled}}
                  @icon="trash-can"
                  @label="discourse_suggested_edits.review.discard"
                />
              </dropdown.item>
            </DDropdownMenu>
          </:content>
        </DMenu>
      {{else}}
        <DButton
          class="btn-transparent --danger suggested-edits-review-footer__discard"
          @action={{@onDiscard}}
          @disabled={{@discardDisabled}}
          @icon="trash-can"
          @label="discourse_suggested_edits.review.discard"
        />
      {{/if}}

      {{#if (and @canDecide this.remaining)}}
        {{#if @onNextUndecided}}
          <DButton
            class="btn-transparent suggested-edits-review-footer__remaining"
            @action={{@onNextUndecided}}
            @disabled={{@isEditing}}
            @title="discourse_suggested_edits.review.next_undecided"
            @translatedLabel={{this.remainingLabel}}
          />
        {{else}}
          <span
            class="suggested-edits-review-footer__remaining"
          >{{this.remainingLabel}}</span>
        {{/if}}
      {{/if}}

      <div class="suggested-edits-review-footer__primary">
        {{#if this.canAcceptMore}}
          {{#unless this.isCompact}}
            <DButton
              class="btn-default suggested-edits-review-footer__accept-all"
              @action={{@onAcceptAll}}
              @disabled={{@acceptAllDisabled}}
              @label={{this.acceptAllLabel}}
            />
          {{/unless}}
        {{/if}}
        <DButton
          class="btn-primary suggested-edits-review-footer__apply"
          @action={{@onApply}}
          @disabled={{@applyDisabled}}
          @translatedLabel={{this.applyLabel}}
        />
      </div>
    </div>
  </template>
}
