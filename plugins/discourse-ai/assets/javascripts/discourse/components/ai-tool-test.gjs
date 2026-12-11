import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { concat, get } from "@ember/helper";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DCookText from "discourse/ui-kit/d-cook-text";
import { i18n } from "discourse-i18n";
import {
  formatParameterChoice,
  parseParameterValue,
} from "../lib/ai-tool-parameters.js";
import { jsonToHtml } from "../lib/utilities.js";

function supportsEmptyString(parameter) {
  return parameter.type === "string" && !parameter.enum?.length;
}

export default class AiToolTest extends Component {
  @tracked testResult;
  @tracked customRaw;
  @tracked error;
  @tracked isLoading = false;
  @tracked lastTestData;

  noDirtyPrompt = () => false;

  booleanValues = ["true", "false"];

  formatChoice = formatParameterChoice;

  get hasCurrentResult() {
    return this.lastTestData === this.args.toolData;
  }

  get missingCredentials() {
    return this.args.toolData.secret_bindings.flatMap((binding, index) =>
      binding.alias && !binding.ai_secret_id
        ? [{ alias: binding.alias, index }]
        : []
    );
  }

  @action
  async runTest(values) {
    this.isLoading = true;
    this.testResult = null;
    this.customRaw = null;
    this.error = null;

    const toolData = this.args.toolData;
    this.lastTestData = toolData;

    try {
      const parameters = Object.fromEntries(
        this.args.parameters.flatMap((parameter, index) => {
          if (supportsEmptyString(parameter) && values[`empty_arg_${index}`]) {
            return [[parameter.name, ""]];
          }
          const value = values[`arg_${index}`];
          if (value == null || value === "") {
            return [];
          }
          if (parameter.enum?.length) {
            return [[parameter.name, parameter.enum[value]]];
          }
          return [
            [
              parameter.name,
              parseParameterValue(value, parameter.type, parameter.item_type),
            ],
          ];
        })
      );

      const base = "/admin/plugins/discourse-ai/ai-tools";
      const url = this.args.toolId
        ? `${base}/${this.args.toolId}/test.json`
        : `${base}/test.json`;
      const response = await ajax(url, {
        type: "POST",
        contentType: "application/json",
        data: JSON.stringify({ ai_tool: toolData, parameters }),
      });
      this.testResult =
        response.output !== null && typeof response.output === "object"
          ? jsonToHtml(response.output)
          : JSON.stringify(response.output);
      this.customRaw = response.custom_raw;
    } catch (error) {
      this.error = extractError(error, error.message);
    } finally {
      this.isLoading = false;
    }
  }

  <template>
    <div class="ai-tool-editor__test" ...attributes>
      <Form
        @onDirtyCheck={{this.noDirtyPrompt}}
        @onSubmit={{this.runTest}}
        as |form data|
      >
        {{#if @parameters.length}}
          <form.Section @title={{i18n "discourse_ai.tools.test_modal.inputs"}}>
            {{#each @parameters as |parameter index|}}
              {{#if
                (and (eq parameter.type "array") (not parameter.enum.length))
              }}
                <form.Field
                  @description={{parameter.description}}
                  @name={{concat "arg_" index}}
                  @title={{parameter.name}}
                  @type="textarea"
                  @validation={{if parameter.required "required"}}
                  as |field|
                >
                  <field.Control @height={{75}} />
                  <p class="ai-tool-editor__test-hint">
                    {{i18n "discourse_ai.tools.test_modal.array_help"}}
                  </p>
                </form.Field>
              {{else if
                (or parameter.enum.length (eq parameter.type "boolean"))
              }}
                <form.Field
                  @description={{parameter.description}}
                  @name={{concat "arg_" index}}
                  @title={{parameter.name}}
                  @type="select"
                  @validation={{if parameter.required "required"}}
                  as |field|
                >
                  <field.Control as |select|>
                    {{#each
                      (if
                        parameter.enum.length parameter.enum this.booleanValues
                      )
                      as |value choiceIndex|
                    }}
                      <select.Option
                        @value={{if parameter.enum.length choiceIndex value}}
                      >{{this.formatChoice value}}</select.Option>
                    {{/each}}
                  </field.Control>
                </form.Field>
              {{else}}
                <form.Field
                  @description={{parameter.description}}
                  @disabled={{get data (concat "empty_arg_" index)}}
                  @name={{concat "arg_" index}}
                  @title={{parameter.name}}
                  @type={{if
                    (or
                      (eq parameter.type "number") (eq parameter.type "integer")
                    )
                    "input-number"
                    "input"
                  }}
                  @validation={{if parameter.required "required"}}
                  as |field|
                >
                  <field.Control
                    step={{if (eq parameter.type "number") "any"}}
                  />
                </form.Field>
                {{#if (supportsEmptyString parameter)}}
                  <form.Field
                    @name={{concat "empty_arg_" index}}
                    @title={{i18n
                      "discourse_ai.tools.test_modal.send_empty_string"
                      name=parameter.name
                    }}
                    @type="checkbox"
                    as |field|
                  >
                    <field.Control />
                  </form.Field>
                {{/if}}
              {{/if}}
            {{/each}}
          </form.Section>
        {{else}}
          <p>{{i18n "discourse_ai.tools.test_modal.no_inputs"}}</p>
        {{/if}}

        <div class="ai-tool-editor__test-controls">
          {{#if @showReferenceFilesNote}}
            <p class="ai-tool-editor__test-hint">
              {{i18n "discourse_ai.tools.test_modal.reference_files_note"}}
            </p>
          {{/if}}

          <form.Actions>
            <form.Submit
              @isLoading={{this.isLoading}}
              @label="discourse_ai.tools.test_modal.run"
            />
            <DButton
              class="btn-default"
              @action={{@onSave}}
              @isLoading={{@isSaving}}
              @label="discourse_ai.tools.save"
            />
          </form.Actions>
        </div>
      </Form>

      {{#if this.hasCurrentResult}}
        {{#if this.error}}
          <div class="ai-tool-editor__test-error">
            <p class="alert alert-error" role="alert">{{this.error}}</p>
            {{#each this.missingCredentials as |binding|}}
              <DButton
                class="btn-default"
                @action={{fn @onCredential binding.index}}
                @translatedLabel={{i18n
                  "discourse_ai.tools.test_modal.choose_credential"
                  alias=binding.alias
                }}
              />
            {{/each}}
          </div>
        {{/if}}
        {{#if (or this.testResult this.customRaw)}}
          <section
            aria-label={{i18n "discourse_ai.tools.test_modal.result"}}
            class="ai-tool-editor__box ai-tool-editor__test-result"
          >
            <h3>{{i18n "discourse_ai.tools.test_modal.result"}}</h3>
            {{#if this.testResult}}
              <div role="status">{{this.testResult}}</div>
            {{/if}}
            {{#if this.customRaw}}
              <DCookText @rawText={{this.customRaw}} />
            {{/if}}
          </section>
        {{/if}}
      {{/if}}
    </div>
  </template>
}
