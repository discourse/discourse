import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

// Review priorities per score type, shared by /review/settings and the
// admin's Moderation › Review › Settings tab. `@settings` is the
// reviewable-settings model.
export default class ReviewableSettings extends Component {
  @service toasts;

  scoreTypes = this.#scoreTypes();

  data = Object.fromEntries(
    this.scoreTypes.map((type) => [type.fieldName, type.reviewable_priority])
  );

  @action
  async save(data) {
    const priorities = Object.fromEntries(
      this.scoreTypes.map((type) => [type.id, parseFloat(data[type.fieldName])])
    );

    try {
      await ajax("/review/settings", {
        type: "PUT",
        data: { reviewable_priorities: priorities },
      });
      this.toasts.success({
        data: { message: i18n("review.settings.saved") },
        duration: "short",
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  #scoreTypes() {
    const username = i18n("review.example_username");

    return (this.args.settings?.reviewable_score_types ?? []).map((type) => ({
      ...type,
      fieldName: String(type.id),
      title: type.title.replace("%{username}", username),
    }));
  }

  <template>
    <Form
      class="reviewable-settings"
      @data={{this.data}}
      @onSubmit={{this.save}}
      as |form|
    >
      <form.Section @title={{i18n "review.settings.priorities.title"}}>
        {{#each this.scoreTypes as |type|}}
          <form.Field
            @format="large"
            @name={{type.fieldName}}
            @title={{type.title}}
            @type="select"
            @validation="required"
            as |field|
          >
            <field.Control as |select|>
              {{#each @settings.reviewable_priorities as |priority|}}
                <select.Option @value={{priority.id}}>
                  {{priority.name}}
                </select.Option>
              {{/each}}
            </field.Control>
          </form.Field>
        {{/each}}
      </form.Section>
      <form.Actions>
        <form.Submit @label="review.settings.save_changes" />
      </form.Actions>
    </Form>
  </template>
}
