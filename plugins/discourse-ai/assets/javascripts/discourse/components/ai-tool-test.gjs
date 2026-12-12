import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DCookText from "discourse/ui-kit/d-cook-text";
import { i18n } from "discourse-i18n";
import { jsonToHtml } from "../lib/utilities.js";

export default class AiToolTest extends Component {
  @tracked testResult;
  @tracked customRaw;
  @tracked isLoading = false;

  noDirtyPrompt = () => false;

  #parameters = {};

  @action
  updateParameter(parameterName, value, { name, set }) {
    this.#parameters[parameterName] = value ?? "";
    return set(name, value);
  }

  @action
  async runTest() {
    this.isLoading = true;
    this.testResult = null;
    this.customRaw = null;
    try {
      const { output, custom_raw: customRaw } = await ajax(
        `/admin/plugins/discourse-ai/ai-tools/${this.args.tool.id}/test.json`,
        {
          type: "POST",
          contentType: "application/json",
          data: JSON.stringify({ parameters: this.#parameters }),
        }
      );
      this.testResult =
        output !== null && typeof output === "object"
          ? jsonToHtml(output)
          : JSON.stringify(output);
      this.customRaw = customRaw;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.isLoading = false;
    }
  }

  <template>
    <div class="ai-tool-editor__test">
      <Form
        @onDirtyCheck={{this.noDirtyPrompt}}
        @onSubmit={{this.runTest}}
        as |form|
      >
        {{#if @tool.parameters.length}}
          <form.Section @title={{i18n "discourse_ai.tools.test_modal.inputs"}}>
            {{#each @tool.parameters as |parameter index|}}
              <form.Field
                @description={{parameter.description}}
                @name={{concat "parameter_" index}}
                @onSet={{fn this.updateParameter parameter.name}}
                @title={{parameter.name}}
                @type="input"
                as |field|
              >
                <field.Control />
              </form.Field>
            {{/each}}
          </form.Section>
        {{else}}
          <p>{{i18n "discourse_ai.tools.test_modal.no_inputs"}}</p>
        {{/if}}
        <form.Actions>
          <form.Submit
            @isLoading={{this.isLoading}}
            @label="discourse_ai.tools.test_modal.run"
          />
        </form.Actions>
      </Form>

      {{#if this.testResult}}
        <section class="ai-tool-editor__test-result">
          <h3>{{i18n "discourse_ai.tools.test_modal.result"}}</h3>
          <div>{{this.testResult}}</div>
        </section>
      {{/if}}
      {{#if this.customRaw}}
        <DCookText @rawText={{this.customRaw}} />
      {{/if}}
    </div>
  </template>
}
