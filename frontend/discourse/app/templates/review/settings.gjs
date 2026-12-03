import { concat, fn } from "@ember/helper";
import ReviewableNav from "discourse/components/reviewable/nav";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default <template>
  <ReviewableNav />

  <div class="reviewable-settings">
    <h4>{{i18n "review.settings.priorities.title"}}</h4>

    {{#each @controller.scoreTypes as |rst|}}
      <div class="reviewable-score-type" data-score-type-id={{rst.id}}>
        <div class="title" id={{concat "reviewable-score-type-" rst.id}}>
          {{~rst.title~}}
        </div>
        <div class="field">
          {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
          {{#if @controller.siteSettings.enable_new_select_controls}}
            <DSelect
              @ariaLabelledBy={{concat "reviewable-score-type-" rst.id}}
              @clearMode="never"
              @onChange={{fn (mut rst.reviewable_priority)}}
              @options={{@controller.settings.reviewable_priorities}}
              @value={{rst.reviewable_priority}}
              @variant="static"
            />
          {{else}}
            <ComboBox
              @content={{@controller.settings.reviewable_priorities}}
              @onChange={{fn (mut rst.reviewable_priority)}}
              @value={{rst.reviewable_priority}}
            />
          {{/if}}
        </div>
      </div>
    {{/each}}

    <div class="reviewable-score-type">
      <div class="title"></div>
      <div class="field">
        <DButton
          class="btn-primary save-settings"
          @action={{@controller.save}}
          @disabled={{@controller.saving}}
          @icon="check"
          @label="review.settings.save_changes"
        />

        {{#if @controller.saved}}
          <span class="saved">{{i18n "review.settings.saved"}}</span>
        {{/if}}
      </div>
    </div>
  </div>
</template>
