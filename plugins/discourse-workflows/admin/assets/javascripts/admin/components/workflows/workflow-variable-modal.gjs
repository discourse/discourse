import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import { isBlank } from "@ember/utils";
import SimpleList from "discourse/admin/components/simple-list";
import Form from "discourse/components/form";
import SettingDefinitionField from "discourse/components/setting-definition-field";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";
import {
  WORKFLOW_VARIABLE_TYPE_VALUES,
  workflowVariableFormValue,
  workflowVariableTypeLabel,
  workflowVariableValueDefinition,
  workflowVariableWireValue,
} from "../../lib/workflows/variable-types.js";

const KEY_PATTERN = /^[a-zA-Z_][a-zA-Z0-9_]*$/;

export default class WorkflowVariableModal extends Component {
  @tracked choices = this.variable?.type_options?.choices ?? [];

  formData = {
    key: this.variable?.key ?? "",
    description: this.variable?.description ?? "",
    variable_type: this.variable?.variable_type ?? "string",
    value: workflowVariableFormValue(
      this.variable?.variable_type ?? "string",
      this.variable?.value
    ),
  };

  get variable() {
    return this.args.model.variable;
  }

  get typeOptions() {
    return WORKFLOW_VARIABLE_TYPE_VALUES.map((id) => ({
      id,
      name: workflowVariableTypeLabel(id),
    }));
  }

  get choicesJoined() {
    return this.choices.join("\n");
  }

  @action
  valueDefinition(variableType) {
    return workflowVariableValueDefinition(variableType, this.choices);
  }

  @action
  setChoices(form, currentValue, values) {
    this.choices = values;

    if (!values.includes(currentValue)) {
      form.set("value", "");
    }
  }

  // A value of the old type rarely fits the new one, and the backend rejects
  // a type change while an incompatible value is stored.
  @action
  onTypeSet(variableType, { set }) {
    set("variable_type", variableType);
    set("value", workflowVariableFormValue(variableType, ""));
  }

  @action
  validateKey(name, value, { addError }) {
    if (isBlank(value)) {
      return;
    }

    if (!KEY_PATTERN.test(value)) {
      addError(name, {
        title: i18n("discourse_workflows.workflow_variables.key"),
        message: i18n(
          "discourse_workflows.workflow_variables.key_format_error"
        ),
      });
      return;
    }

    const isDuplicate = this.args.model.variables.some(
      (variable) => variable.key === value && variable.id !== this.variable?.id
    );

    if (isDuplicate) {
      addError(name, {
        title: i18n("discourse_workflows.workflow_variables.key"),
        message: i18n(
          "discourse_workflows.workflow_variables.key_duplicate_error"
        ),
      });
    }
  }

  @action
  async handleSubmit(data) {
    try {
      await this.args.model.onSave({
        key: data.key,
        description: data.description,
        variable_type: data.variable_type,
        type_options:
          data.variable_type === "enum" ? { choices: this.choices } : {},
        value: workflowVariableWireValue(data.variable_type, data.value),
      });
      this.args.closeModal();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DModal
      class="workflows-variable-modal"
      @closeModal={{@closeModal}}
      @title={{if
        this.variable
        (i18n "discourse_workflows.workflow_variables.edit_variable")
        (i18n "discourse_workflows.workflow_variables.add_variable")
      }}
    >
      <:body>
        <Form
          class="workflows-configurator-form"
          @data={{this.formData}}
          @onSubmit={{this.handleSubmit}}
          as |form transientData|
        >
          <form.Field
            @description={{trustHTML
              (i18n "discourse_workflows.workflow_variables.key_description")
            }}
            @format="full"
            @name="key"
            @title={{i18n "discourse_workflows.workflow_variables.key"}}
            @type="input"
            @validate={{this.validateKey}}
            @validation="required|length:1,100"
            as |field|
          >
            <field.Control
              placeholder={{i18n
                "discourse_workflows.variables.key_placeholder"
              }}
            />
          </form.Field>

          <form.Field
            @format="full"
            @name="variable_type"
            @onSet={{this.onTypeSet}}
            @title={{i18n "discourse_workflows.workflow_variables.type"}}
            @type="select"
            @validation="required"
            as |field|
          >
            <field.Control @options={{this.typeOptions}} @variant="static" />
          </form.Field>

          {{#if (eq transientData.variable_type "enum")}}
            <form.Container
              @description={{i18n
                "discourse_workflows.workflow_variables.choices_description"
              }}
              @format="full"
              @title={{i18n "discourse_workflows.workflow_variables.choices"}}
            >
              <SimpleList
                @onChange={{fn this.setChoices form transientData.value}}
                @values={{this.choicesJoined}}
              />
            </form.Container>
          {{/if}}

          {{#let
            (this.valueDefinition transientData.variable_type)
            as |definition|
          }}
            <SettingDefinitionField
              @definition={{definition}}
              @form={{form}}
              @format="full"
              @name="value"
              @showOptional={{false}}
            />
          {{/let}}

          <form.Field
            @description={{i18n
              "discourse_workflows.workflow_variables.description_description"
            }}
            @format="full"
            @name="description"
            @title={{i18n "discourse_workflows.workflow_variables.description"}}
            @type="textarea"
            @validation="length:,500"
            as |field|
          >
            <field.Control @height={{80}} />
          </form.Field>

          <form.Submit />
        </Form>
      </:body>
    </DModal>
  </template>
}
