import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default class AiFormTemplateTranslate extends Component {
  static shouldRender({ translationData }) {
    return translationData?.ai_suggestions_available === true;
  }

  @service toasts;

  @tracked loading = false;

  get disabled() {
    return this.loading || this.args.outletArgs.saving;
  }

  @action
  async suggest() {
    const {
      formTemplateId,
      locale,
      revision,
      values: initialValues,
    } = this.args.outletArgs;
    const keys = Object.entries(initialValues)
      .filter(([, value]) => !value?.trim())
      .map(([key]) => key);
    if (!keys.length) {
      this.toasts.info({
        data: {
          message: i18n(
            "discourse_ai.translations.form_templates.no_suggestions"
          ),
        },
      });
      return;
    }
    this.loading = true;
    try {
      const { suggestions, incomplete } = await ajax(
        "/admin/plugins/discourse-ai/form-template-translation-suggestions.json",
        {
          type: "POST",
          contentType: "application/json",
          data: JSON.stringify({
            form_template_id: formTemplateId,
            locale,
            revision,
            keys,
          }),
        }
      );
      if (
        this.isDestroying ||
        this.args.outletArgs.saving ||
        this.args.outletArgs.locale !== locale ||
        this.args.outletArgs.revision !== revision
      ) {
        return;
      }
      const { values, setValues } = this.args.outletArgs;
      const missing = Object.entries(suggestions).filter(
        ([key]) => !values[key]?.trim()
      );
      if (missing.length) {
        await setValues(Object.fromEntries(missing));
      }
      if (incomplete) {
        this.toasts.warning({
          data: {
            message: i18n(
              "discourse_ai.translations.form_templates.incomplete_suggestions"
            ),
          },
        });
      } else if (!missing.length) {
        this.toasts.info({
          data: {
            message: i18n(
              "discourse_ai.translations.form_templates.no_suggestions"
            ),
          },
        });
      }
    } catch (error) {
      popupAjaxError(error);
    } finally {
      if (!this.isDestroying) {
        this.loading = false;
      }
    }
  }

  <template>
    <DButton
      class="btn-default"
      @action={{this.suggest}}
      @disabled={{this.disabled}}
      @icon="discourse-sparkles"
      @label="discourse_ai.translations.form_templates.suggest"
    />
  </template>
}
