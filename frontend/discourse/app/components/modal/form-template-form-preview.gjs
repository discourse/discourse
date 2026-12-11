import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import { scheduleOnce } from "@ember/runloop";
import { trustHTML } from "@ember/template";
import Wrapper from "discourse/components/form-template-field/wrapper";
import { ajax } from "discourse/lib/ajax";
import { debounce } from "discourse/lib/decorators";
import { collectFormTemplateAnswers } from "discourse/lib/form-template-validation";
import { cook } from "discourse/lib/text";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

export default class FormTemplateFormPreview extends Component {
  @tracked postPreview;
  @tracked previewError = false;
  #form;
  #template;
  #previewRevision = 0;

  @action
  captureForm(form) {
    this.#form = form;
  }

  @action
  captureTemplate(template) {
    this.#template = template;
    scheduleOnce("afterRender", this, this.updatePreview);
  }

  @action
  preventSubmit(event) {
    event.preventDefault();
  }

  @action
  updatePreview() {
    this._updatePreview(++this.#previewRevision);
  }

  @debounce(300)
  async _updatePreview(revision) {
    if (!this.isDestroying && this.#template && this.#form) {
      const answers = collectFormTemplateAnswers(
        this.#form,
        this.#template,
        false
      );
      if (!answers) {
        return;
      }
      try {
        const { raw } = await ajax(
          `/admin/customize/form-templates/${this.args.model.formTemplateId}/translations/preview.json`,
          { type: "POST", data: { answers: JSON.stringify(answers) } }
        );
        const preview = await cook(raw);
        if (!this.isDestroying && revision === this.#previewRevision) {
          this.previewError = false;
          this.postPreview = preview;
        }
      } catch {
        if (!this.isDestroying && revision === this.#previewRevision) {
          this.previewError = true;
          this.postPreview = null;
        }
      }
    }
  }

  <template>
    <DModal
      class="form-template-form-preview-modal"
      @closeModal={{@closeModal}}
      @title={{i18n "admin.form_templates.preview_modal.title"}}
    >
      <:body>
        {{#if @model.showPostPreview}}
          <form
            {{didInsert this.captureForm}}
            {{on "submit" this.preventSubmit}}
          >
            <Wrapper
              @content={{@model.content}}
              @onChange={{this.updatePreview}}
              @onSelectFormTemplate={{this.captureTemplate}}
              @preview={{true}}
              @translatedFields={{@model.translatedFields}}
            />
          </form>
          <h3>{{i18n "admin.form_templates.translations.post_preview"}}</h3>
          {{#if this.previewError}}
            <p class="alert alert-error">{{i18n
                "admin.form_templates.translations.preview_error"
              }}</p>
          {{/if}}
          <div class="cooked">{{trustHTML this.postPreview}}</div>
        {{else}}
          <Wrapper @content={{@content}} @preview={{true}} />
        {{/if}}
      </:body>
    </DModal>
  </template>
}
