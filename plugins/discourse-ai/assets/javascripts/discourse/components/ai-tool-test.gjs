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

function matchesItemType(value, type) {
  if (type === "integer") {
    return Number.isInteger(value);
  }
  if (type === "number") {
    return Number.isFinite(value);
  }
  const actualType = Array.isArray(value)
    ? "array"
    : value === null
      ? "null"
      : typeof value;
  return actualType === type;
}

export default class AiToolTest extends Component {
  @tracked testResult;
  @tracked customRaw;
  @tracked isLoading = false;

  noDirtyPrompt = () => false;

  #form;
  #parameters = Object.create(null);

  @action
  registerForm(api) {
    this.#form = api;
  }

  @action
  updateParameter(parameterName, value, { name, set }) {
    this.#parameters[parameterName] = value ?? "";
    return set(name, value);
  }

  @action
  async runTest() {
    this.testResult = null;
    this.customRaw = null;
    const parameters = this.#testParameters();
    if (!parameters) {
      return;
    }

    this.isLoading = true;
    try {
      const { output, custom_raw: customRaw } = await ajax(
        `/admin/plugins/discourse-ai/ai-tools/${this.args.tool.id}/test.json`,
        {
          type: "POST",
          contentType: "application/json",
          data: JSON.stringify({ parameters }),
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

  #testParameters() {
    const parameters = { ...this.#parameters };
    for (const [index, parameter] of this.args.tool.parameters.entries()) {
      const { name, type, item_type: itemType } = parameter;
      if (type !== "array") {
        continue;
      }

      const input = this.#parameters[name];
      if (!input?.trim()) {
        delete parameters[name];
        continue;
      }

      let items;
      try {
        items = JSON.parse(input);
      } catch {
        items = null;
      }

      let error;
      if (!Array.isArray(items)) {
        error = i18n("discourse_ai.tools.test_modal.invalid_array");
      } else if (
        itemType &&
        items.some((item) => !matchesItemType(item, itemType))
      ) {
        error = i18n("discourse_ai.tools.test_modal.invalid_array_items", {
          type: itemType,
        });
      }

      if (error) {
        this.#form.addError(`parameter_${index}`, {
          title: name,
          message: error,
        });
        return;
      }
      parameters[name] = items;
    }
    return parameters;
  }

  <template>
    <div class="ai-tool-editor__test">
      <Form
        @onDirtyCheck={{this.noDirtyPrompt}}
        @onRegisterApi={{this.registerForm}}
        @onSubmit={{this.runTest}}
        as |form|
      >
        {{#if @tool.parameters.length}}
          <form.Section @title={{i18n "discourse_ai.tools.test_modal.inputs"}}>
            {{#each @tool.parameters as |parameter index|}}
              <form.Field
                @description={{parameter.description}}
                @helpText={{if
                  (eq parameter.type "array")
                  (i18n "discourse_ai.tools.test_modal.array_input_hint")
                }}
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
