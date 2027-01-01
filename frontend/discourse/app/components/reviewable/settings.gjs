import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

/**
 * The review priority of each score type, on /review/settings and in the
 * admin's Moderation › Review › Settings tab.
 *
 * @param {object} settings - The reviewable-settings model.
 */
export default class ReviewableSettings extends Component {
  @service siteSettings;

  @tracked saving = false;
  @tracked saved = false;

  scoreTypes = this.#scoreTypes();

  @action
  async save() {
    const priorities = {};
    this.scoreTypes.forEach((st) => {
      priorities[st.id] = parseFloat(st.reviewable_priority);
    });

    this.saving = true;
    try {
      await ajax("/review/settings", {
        type: "PUT",
        data: { reviewable_priorities: priorities },
      });
      this.saved = true;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  #scoreTypes() {
    const username = i18n("review.example_username");

    return this.args.settings?.reviewable_score_types?.map((type) => ({
      ...type,
      title: type.title.replace("%{username}", username),
    }));
  }

  <template>
    <div class="reviewable-settings">
      <h4>{{i18n "review.settings.priorities.title"}}</h4>

      {{#each this.scoreTypes as |rst|}}
        <div class="reviewable-score-type" data-score-type-id={{rst.id}}>
          <div class="title" id={{concat "reviewable-score-type-" rst.id}}>
            {{~rst.title~}}
          </div>
          <div class="field">
            {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
            {{#if this.siteSettings.enable_new_select_controls}}
              <DSelect
                @ariaLabelledBy={{concat "reviewable-score-type-" rst.id}}
                @clearMode="never"
                @onChange={{fn (mut rst.reviewable_priority)}}
                @options={{@settings.reviewable_priorities}}
                @value={{rst.reviewable_priority}}
                @variant="static"
              />
            {{else}}
              <ComboBox
                @content={{@settings.reviewable_priorities}}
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
            @action={{this.save}}
            @disabled={{this.saving}}
            @icon="check"
            @label="review.settings.save_changes"
          />

          {{#if this.saved}}
            <span class="saved">{{i18n "review.settings.saved"}}</span>
          {{/if}}
        </div>
      </div>
    </div>
  </template>
}
