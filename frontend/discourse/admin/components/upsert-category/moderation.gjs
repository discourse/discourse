import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import withEventValue from "discourse/helpers/with-event-value";
import {
  AUTO_GROUPS,
  POSTING_REVIEW_GROUP_BASED_MODES,
} from "discourse/lib/constants";
import ComboBox from "discourse/select-kit/components/combo-box";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DRelativeTimePicker from "discourse/ui-kit/d-relative-time-picker";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { i18n } from "discourse-i18n";

export default class UpsertCategoryModeration extends Component {
  @service site;
  @service siteSettings;

  get hiddenRelativeIntervals() {
    return ["mins"];
  }

  get moderatingGroupIds() {
    return this.args.transientData?.moderating_group_ids;
  }

  get autoCloseHours() {
    return this.args.transientData?.auto_close_hours;
  }

  get defaultSlowModeMinutes() {
    const seconds = this.args.transientData?.default_slow_mode_seconds;
    return seconds ? seconds / 60 : null;
  }

  get categorySetting() {
    return this.args.transientData?.category_setting;
  }

  get numAutoBumpDaily() {
    return this.categorySetting?.num_auto_bump_daily;
  }

  get autoBumpCooldownDays() {
    return this.categorySetting?.auto_bump_cooldown_days;
  }

  get postingReviewModeOptions() {
    return [
      { name: i18n("category.posting_review_modes.no_one"), value: "no_one" },
      {
        name: i18n("category.posting_review_modes.everyone"),
        value: "everyone",
      },
      {
        name: i18n("category.posting_review_modes.everyone_except"),
        value: "everyone_except",
      },
      {
        name: i18n("category.posting_review_modes.no_one_except"),
        value: "no_one_except",
      },
    ];
  }

  get postingReviewGroups() {
    return this.site.groups.filter(
      (group) => group.id !== AUTO_GROUPS.anonymous_users.id
    );
  }

  get topicModeRequiresGroups() {
    return POSTING_REVIEW_GROUP_BASED_MODES.includes(
      this.categorySetting?.topic_posting_review_mode
    );
  }

  get replyModeRequiresGroups() {
    return POSTING_REVIEW_GROUP_BASED_MODES.includes(
      this.categorySetting?.reply_posting_review_mode
    );
  }

  get topicGroupChooserTitle() {
    return this.categorySetting?.topic_posting_review_mode === "no_one_except"
      ? i18n("category.posting_review_groups_require_approval")
      : i18n("category.posting_review_groups_no_approval");
  }

  get replyGroupChooserTitle() {
    return this.categorySetting?.reply_posting_review_mode === "no_one_except"
      ? i18n("category.posting_review_groups_require_approval")
      : i18n("category.posting_review_groups_no_approval");
  }

  @action
  onAutoCloseDurationChange(minutes) {
    let hours = minutes ? minutes / 60 : null;
    this.args.form.set("auto_close_hours", hours);
  }

  @action
  onDefaultSlowModeDurationChange(minutes) {
    let seconds = minutes ? minutes * 60 : null;
    this.args.form.set("default_slow_mode_seconds", seconds);
  }

  @action
  onCategoryModeratingGroupsChange(groupIds) {
    this.args.form.set("moderating_group_ids", groupIds);
  }

  @action
  onNumAutoBumpDailyChange(value) {
    this.#updateCategorySetting("num_auto_bump_daily", value);
  }

  @action
  onAutoBumpCooldownDaysChange(value) {
    this.#updateCategorySetting("auto_bump_cooldown_days", value);
  }

  @action
  onTopicPostingReviewModeChange(value) {
    this.#updateCategorySetting("topic_posting_review_mode", value);
    if (!POSTING_REVIEW_GROUP_BASED_MODES.includes(value)) {
      this.args.form.set("topic_posting_review_group_ids", []);
    }
  }

  @action
  onReplyPostingReviewModeChange(value) {
    this.#updateCategorySetting("reply_posting_review_mode", value);
    if (!POSTING_REVIEW_GROUP_BASED_MODES.includes(value)) {
      this.args.form.set("reply_posting_review_group_ids", []);
    }
  }

  @action
  validatePostingReviewGroups(name, value, { addError }) {
    if (!value?.length) {
      const type = name.startsWith("topic") ? "topic" : "reply";
      addError(name, {
        title: i18n(`category.require_${type}_approval_for`),
        message: i18n("category.validations.groups_required"),
      });
    }
  }

  #updateCategorySetting(key, value) {
    this.args.form.set("category_setting", {
      ...(this.categorySetting || {}),
      [key]: value,
    });
  }

  <template>
    {{#if this.siteSettings.enable_category_group_moderation}}
      <@form.Container @title={{i18n "category.reviewable_by_group"}}>
        {{! TODO (select-kit-replacement-cleanup) }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelectGroup
            @multiple={{true}}
            @onChange={{this.onCategoryModeratingGroupsChange}}
            @texts={{hash ariaLabel=(i18n "category.reviewable_by_group")}}
            @value={{this.moderatingGroupIds}}
          />
        {{else}}
          {{! TODO (select-kit-replacement-cleanup) }}
          <GroupChooser
            @content={{this.site.groups}}
            @onChange={{this.onCategoryModeratingGroupsChange}}
            @value={{this.moderatingGroupIds}}
          />
        {{/if}}
      </@form.Container>
    {{/if}}

    <@form.Container @title={{i18n "category.default_slow_mode"}}>
      <DRelativeTimePicker
        @durationMinutes={{this.defaultSlowModeMinutes}}
        @id="category-default-slow-mode"
        @onChange={{this.onDefaultSlowModeDurationChange}}
      />
    </@form.Container>

    <@form.Container @title={{i18n "topic.auto_close.label"}}>
      <DRelativeTimePicker
        @durationHours={{this.autoCloseHours}}
        @hiddenIntervals={{this.hiddenRelativeIntervals}}
        @id="topic-auto-close"
        @onChange={{this.onAutoCloseDurationChange}}
      />
    </@form.Container>

    <@form.Field
      @format="full"
      @name="auto_close_based_on_last_post"
      @title={{i18n "topic.auto_close.based_on_last_post"}}
      @type="checkbox"
      as |field|
    >
      <field.Control />
    </@form.Field>

    <@form.Container @title={{i18n "category.num_auto_bump_daily"}}>
      <input
        id="category-number-daily-bump"
        min="0"
        type="number"
        value={{this.numAutoBumpDaily}}
        {{on "input" (withEventValue this.onNumAutoBumpDailyChange)}}
      />
    </@form.Container>

    <@form.Container @title={{i18n "category.auto_bump_cooldown_days"}}>
      <input
        id="category-auto-bump-cooldown-days"
        min="0"
        type="number"
        value={{this.autoBumpCooldownDays}}
        {{on "input" (withEventValue this.onAutoBumpCooldownDaysChange)}}
      />
    </@form.Container>

    <@form.Section @title={{i18n "category.new_topic_approval"}}>
      <@form.Object @name="category_setting" as |object|>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <object.Field
            @format="full"
            @name="topic_posting_review_mode"
            @onSet={{this.onTopicPostingReviewModeChange}}
            @title={{i18n "category.require_topic_approval_for"}}
            @type="select"
            as |field|
          >
            <field.Control
              @clearMode="never"
              @options={{this.postingReviewModeOptions}}
              @valueField="value"
              @variant="static"
            />
          </object.Field>
        {{else}}
          <object.Field
            @format="full"
            @name="topic_posting_review_mode"
            @title={{i18n "category.require_topic_approval_for"}}
            @type="custom"
            as |field|
          >
            <field.Control>
              <ComboBox
                @content={{this.postingReviewModeOptions}}
                @onChange={{this.onTopicPostingReviewModeChange}}
                @options={{hash placementStrategy="absolute"}}
                @value={{field.value}}
                @valueProperty="value"
              />
            </field.Control>
          </object.Field>
        {{/if}}

        {{#if this.topicModeRequiresGroups}}
          <@form.Field
            @format="full"
            @name="topic_posting_review_group_ids"
            @title={{this.topicGroupChooserTitle}}
            @type="custom"
            @validate={{this.validatePostingReviewGroups}}
            as |field|
          >
            <field.Control>
              {{! TODO (select-kit-replacement-cleanup) }}
              {{#if this.siteSettings.enable_new_select_controls}}
                <DSelectGroup
                  class="posting-review-group-chooser"
                  @describedBy={{field.describedBy}}
                  @disabled={{field.disabled}}
                  @id={{field.id}}
                  @invalid={{if field.error true false}}
                  @multiple={{true}}
                  @onChange={{field.set}}
                  @options={{this.postingReviewGroups}}
                  @texts={{hash
                    ariaLabel=field.title
                    placeholder=(i18n
                      "category.posting_review_groups_placeholder"
                    )
                  }}
                  @value={{field.value}}
                />
              {{else}}
                {{! TODO (select-kit-replacement-cleanup) }}
                <GroupChooser
                  class="posting-review-group-chooser"
                  @content={{this.postingReviewGroups}}
                  @onChange={{field.set}}
                  @options={{hash
                    none="category.posting_review_groups_placeholder"
                  }}
                  @value={{field.value}}
                />
              {{/if}}
            </field.Control>
          </@form.Field>
        {{/if}}
      </@form.Object>
    </@form.Section>

    <@form.Section @title={{i18n "category.new_reply_approval"}}>
      <@form.Object @name="category_setting" as |object|>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <object.Field
            @format="full"
            @name="reply_posting_review_mode"
            @onSet={{this.onReplyPostingReviewModeChange}}
            @title={{i18n "category.require_reply_approval_for"}}
            @type="select"
            as |field|
          >
            <field.Control
              @clearMode="never"
              @options={{this.postingReviewModeOptions}}
              @valueField="value"
              @variant="static"
            />
          </object.Field>
        {{else}}
          <object.Field
            @format="full"
            @name="reply_posting_review_mode"
            @title={{i18n "category.require_reply_approval_for"}}
            @type="custom"
            as |field|
          >
            <field.Control>
              <ComboBox
                @content={{this.postingReviewModeOptions}}
                @onChange={{this.onReplyPostingReviewModeChange}}
                @options={{hash placementStrategy="absolute"}}
                @value={{field.value}}
                @valueProperty="value"
              />
            </field.Control>
          </object.Field>
        {{/if}}

        {{#if this.replyModeRequiresGroups}}
          <@form.Field
            @format="full"
            @name="reply_posting_review_group_ids"
            @title={{this.replyGroupChooserTitle}}
            @type="custom"
            @validate={{this.validatePostingReviewGroups}}
            as |field|
          >
            <field.Control>
              {{! TODO (select-kit-replacement-cleanup) }}
              {{#if this.siteSettings.enable_new_select_controls}}
                <DSelectGroup
                  class="posting-review-group-chooser"
                  @describedBy={{field.describedBy}}
                  @disabled={{field.disabled}}
                  @id={{field.id}}
                  @invalid={{if field.error true false}}
                  @multiple={{true}}
                  @onChange={{field.set}}
                  @options={{this.postingReviewGroups}}
                  @texts={{hash
                    ariaLabel=field.title
                    placeholder=(i18n
                      "category.posting_review_groups_placeholder"
                    )
                  }}
                  @value={{field.value}}
                />
              {{else}}
                {{! TODO (select-kit-replacement-cleanup) }}
                <GroupChooser
                  class="posting-review-group-chooser"
                  @content={{this.postingReviewGroups}}
                  @onChange={{field.set}}
                  @options={{hash
                    none="category.posting_review_groups_placeholder"
                  }}
                  @value={{field.value}}
                />
              {{/if}}
            </field.Control>
          </@form.Field>
        {{/if}}
      </@form.Object>
    </@form.Section>
  </template>
}
