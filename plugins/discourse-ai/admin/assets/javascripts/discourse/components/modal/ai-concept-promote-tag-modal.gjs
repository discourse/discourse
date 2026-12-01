import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import { i18n } from "discourse-i18n";

export default class AiConceptPromoteTagModal extends Component {
  @service siteSettings;
  @service toasts;

  get maxTagLength() {
    return this.siteSettings.max_tag_length || 20;
  }

  get tagNameValidation() {
    return `required|length:1,${this.maxTagLength}`;
  }

  get affectedTopicsMessage() {
    const count = Number(this.args.model.topicsCount) || 0;

    if (count > 0) {
      return i18n("discourse_ai.concepts.promote_to_tag.affected_topics", {
        count,
      });
    }

    return i18n("discourse_ai.concepts.promote_to_tag.affected_topics_none");
  }

  @cached
  get formData() {
    return {
      tag_name: this.#suggestTagName(this.args.model.concept.name),
      tag_description: this.args.model.concept.description || "",
    };
  }

  @action
  async submitPromote(data) {
    try {
      const response = await ajax(
        `/admin/plugins/discourse-ai/ai-concepts/${this.args.model.concept.id}/promote-to-tag.json`,
        {
          type: "POST",
          contentType: "application/json",
          data: JSON.stringify({
            tag_name: data.tag_name.trim(),
            tag_description: (data.tag_description || "").trim(),
          }),
        }
      );

      const count = response.tagged_topics_count || 0;
      let message;
      if (count > 0) {
        const key = response.queued
          ? "discourse_ai.concepts.promote_to_tag.success_queued"
          : "discourse_ai.concepts.promote_to_tag.success";
        message = i18n(key, {
          tag: response.tag.name,
          count,
        });
      } else {
        message = i18n("discourse_ai.concepts.promote_to_tag.success_none", {
          tag: response.tag.name,
        });
      }

      this.toasts.success({
        data: { message },
        duration: "short",
      });

      this.args.model.onPromoted?.(response);
      this.args.closeModal();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  #suggestTagName(name) {
    let cleaned = String(name || "")
      .trim()
      .replace(/\s+/g, "-")
      .replace(/[\/\?#\[\]@!\$&'\(\)\*\+,;=%\\`^\s|\{\}"<>]+/g, "")
      .replace(/-{2,}/g, "-")
      .replace(/^\.+|\.+$/g, "");

    if (this.siteSettings.force_lowercase_tags) {
      cleaned = cleaned.toLowerCase();
    }

    return cleaned.substring(0, this.maxTagLength).replace(/[-.]+$/, "");
  }

  <template>
    <DModal
      class="ai-concept-promote-tag-modal"
      @closeModal={{@closeModal}}
      @title={{i18n
        "discourse_ai.concepts.promote_to_tag.title"
        name=@model.concept.name
      }}
    >
      <:body>
        <p class="ai-concept-promote-tag-modal__summary">
          {{this.affectedTopicsMessage}}
        </p>

        <Form
          class="ai-concept-promote-tag-modal__form"
          @data={{this.formData}}
          @onSubmit={{this.submitPromote}}
          as |form|
        >
          <form.Field
            @format="full"
            @name="tag_name"
            @title={{i18n "discourse_ai.concepts.promote_to_tag.tag_name"}}
            @type="input"
            @validation={{this.tagNameValidation}}
            as |field|
          >
            <field.Control maxlength={{this.maxTagLength}} />
          </form.Field>

          <form.Field
            @format="full"
            @name="tag_description"
            @title={{i18n
              "discourse_ai.concepts.promote_to_tag.tag_description"
            }}
            @type="textarea"
            @validation="length:0,1000"
            as |field|
          >
            <field.Control />
          </form.Field>

          <form.Actions>
            <form.Submit
              class="btn-primary ai-concept-promote-tag-modal__submit"
              @label="discourse_ai.concepts.promote_to_tag.submit"
            />
            <DModalCancel @close={{@closeModal}} />
          </form.Actions>
        </Form>
      </:body>
    </DModal>
  </template>
}
