import Component from "@glimmer/component";
import { concat } from "@ember/helper";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";
import {
  formatParameterChoice,
  parseParameterValue,
} from "../../lib/ai-tool-parameters.js";
import { toPlainObject } from "../../lib/utilities.js";

const DEFAULT_ARRAY_ITEM_TYPE = "string";
const ARRAY_ITEM_TYPES = ["string", "number", "integer", "boolean"];
const PARAMETER_TYPES = [...ARRAY_ITEM_TYPES, "array"];

function isLegacyArrayItemType(itemType) {
  return ["array", "null", "object"].includes(itemType);
}

const EMPTY_PARAMETER = {
  name: "",
  type: "string",
  description: "",
  required: false,
  isEnum: false,
};

export default class AiToolParametersModal extends Component {
  data = {
    parameters: this.args.model.parameters.length
      ? toPlainObject(this.args.model.parameters).map((parameter) => ({
          ...parameter,
          enum: parameter.enum?.map(formatParameterChoice),
        }))
      : [{ ...EMPTY_PARAMETER }],
  };

  emptyParameter = EMPTY_PARAMETER;

  #form;

  @action
  async apply({ parameters }) {
    const updated = toPlainObject(parameters);
    const savedParameters = toPlainObject(this.args.model.parameters);
    let invalid = false;
    updated.forEach((parameter, index) => {
      if (!parameter.isEnum) {
        return;
      }

      if (parameter.type === "array") {
        const savedIndex = savedParameters.findIndex(
          (saved) =>
            ["name", "type", "item_type"].every(
              (field) => (saved[field] ?? null) === (parameter[field] ?? null)
            ) &&
            JSON.stringify(saved.enum?.map(formatParameterChoice)) ===
              JSON.stringify(parameter.enum)
        );
        if (savedIndex !== -1) {
          const [saved] = savedParameters.splice(savedIndex, 1);
          parameter.enum = saved.enum;
          return;
        }
      }

      const seen = new Set();
      parameter.enum = parameter.enum.map((value, valueIndex) => {
        const field = `parameters.${index}.enum.${valueIndex}`;
        try {
          const typed = parseParameterValue(
            value,
            parameter.type,
            parameter.item_type ?? DEFAULT_ARRAY_ITEM_TYPE
          );
          if (
            parameter.type === "array" &&
            typed
              .flat(Infinity)
              .some((item) => item !== null && typeof item === "object")
          ) {
            throw new Error(
              i18n("discourse_ai.tools.invalid_array_enum_object")
            );
          }
          const key = JSON.stringify(typed);
          if (seen.has(key)) {
            throw new Error(i18n("discourse_ai.tools.duplicate_enum_values"));
          }
          seen.add(key);
          return typed;
        } catch (error) {
          invalid = true;
          this.#form.addError(field, { message: error.message });
          return value;
        }
      });
    });

    if (!invalid) {
      await this.args.model.onApply(updated);
      this.args.closeModal();
    }
  }

  @action
  applyChanges() {
    return this.#form.submit();
  }

  @action
  registerForm(api) {
    this.#form = api;
  }

  @action
  async changeType(parameter, value, { name, parentName, set }) {
    if (value === "array" && !parameter.item_type) {
      await set(`${parentName}.item_type`, DEFAULT_ARRAY_ITEM_TYPE);
    }
    await set(name, value);
  }

  @action
  toggleIsEnum(value, { name, parentName, set }) {
    set(`${parentName}.enum`, value ? [""] : []);
    set(name, value);
  }

  <template>
    <DModal
      class="ai-tool-parameters-modal"
      @closeModal={{@closeModal}}
      @title={{i18n "discourse_ai.tools.manage_parameters"}}
    >
      <:body>
        <Form
          @commitOnSubmit={{false}}
          @data={{this.data}}
          @onRegisterApi={{this.registerForm}}
          @onSubmit={{this.apply}}
          as |form|
        >
          <form.Collection
            @name="parameters"
            as |collection index collectionData|
          >
            <form.Container class="ai-tool-parameter">
              <form.Row as |row|>
                <row.Col @size={{6}}>
                  <collection.Field
                    @format="full"
                    @name="name"
                    @title={{i18n "discourse_ai.tools.parameter_name"}}
                    @type="input"
                    @validation="required|length:1,100"
                    as |field|
                  >
                    <field.Control />
                  </collection.Field>
                </row.Col>

                <row.Col @size={{6}}>
                  <collection.Field
                    @format="full"
                    @name="type"
                    @onSet={{fn this.changeType collectionData}}
                    @title={{i18n "discourse_ai.tools.parameter_type"}}
                    @type="select"
                    @validation="required"
                    as |field|
                  >
                    <field.Control as |select|>
                      {{#each PARAMETER_TYPES as |type|}}
                        <select.Option @value={{type}}>{{type}}</select.Option>
                      {{/each}}
                    </field.Control>
                  </collection.Field>
                </row.Col>

                {{#if (eq collectionData.type "array")}}
                  <row.Col @size={{6}}>
                    <collection.Field
                      @format="full"
                      @name="item_type"
                      @title={{i18n "discourse_ai.tools.parameter_item_type"}}
                      @type="select"
                      as |field|
                    >
                      <field.Control
                        @nonePlaceholder={{i18n
                          "discourse_ai.tools.unspecified_item_type"
                        }}
                        as |select|
                      >
                        {{#each ARRAY_ITEM_TYPES as |type|}}
                          <select.Option
                            @value={{type}}
                          >{{type}}</select.Option>
                        {{/each}}
                        {{#if (isLegacyArrayItemType collectionData.item_type)}}
                          <select.Option @value={{collectionData.item_type}}>
                            {{collectionData.item_type}}
                          </select.Option>
                        {{/if}}
                      </field.Control>
                    </collection.Field>
                  </row.Col>
                {{/if}}
              </form.Row>

              <form.Row as |row|>
                <row.Col @size={{12}}>
                  <collection.Field
                    @format="full"
                    @name="description"
                    @title={{i18n "discourse_ai.tools.parameter_description"}}
                    @type="input"
                    @validation="required|length:1,1000"
                    as |field|
                  >
                    <field.Control
                      class="ai-tool-editor__parameter-description"
                    />
                  </collection.Field>
                </row.Col>
              </form.Row>

              <form.Row as |row|>
                <row.Col>
                  <collection.Field
                    @name="required"
                    @title={{i18n "discourse_ai.tools.parameter_required"}}
                    @type="checkbox"
                    as |field|
                  >
                    <field.Control />
                  </collection.Field>
                </row.Col>

                <row.Col>
                  <collection.Field
                    @name="isEnum"
                    @onSet={{this.toggleIsEnum}}
                    @title={{i18n "discourse_ai.tools.parameter_enum"}}
                    @type="checkbox"
                    as |field|
                  >
                    <field.Control />
                  </collection.Field>
                </row.Col>

                {{#if collectionData.isEnum}}
                  <row.Col @size={{8}}>
                    <collection.Collection @name="enum" as |child childIndex|>
                      <form.Container class="ai-tool-parameter__enum-values">
                        <child.Field
                          @description={{if
                            (and
                              (eq collectionData.type "array") (eq childIndex 0)
                            )
                            (i18n
                              (if
                                collectionData.item_type
                                "discourse_ai.tools.array_enum_help"
                                "discourse_ai.tools.untyped_array_enum_help"
                              )
                            )
                          }}
                          @title={{i18n "discourse_ai.tools.enum_value"}}
                          @type="input"
                          @validation="required"
                          as |field|
                        >
                          <field.Control />

                          {{#if
                            (and
                              (gt collectionData.enum.length 1)
                              (gt childIndex 0)
                            )
                          }}
                            <form.Button
                              class="btn-danger"
                              @action={{fn child.remove childIndex}}
                              @icon="trash-can"
                              @title="discourse_ai.tools.remove_enum_value"
                            />
                          {{/if}}
                        </child.Field>
                      </form.Container>
                    </collection.Collection>
                  </row.Col>

                  <row.Col @size={{8}}>
                    <form.Button
                      @action={{fn
                        form.addItemToCollection
                        (concat "parameters." index ".enum")
                        ""
                      }}
                      @icon="plus"
                      @label="discourse_ai.tools.add_enum_value"
                    />
                  </row.Col>
                {{/if}}
              </form.Row>
              <form.Row as |row|>
                <row.Col class="ai-tool-parameter-actions">
                  <form.Button
                    class="btn-danger"
                    @action={{fn collection.remove index}}
                    @icon="trash-can"
                    @label="discourse_ai.tools.remove_parameter"
                  />
                </row.Col>
              </form.Row>
            </form.Container>
          </form.Collection>

          <form.Button
            class="btn-default"
            @action={{fn
              form.addItemToCollection
              "parameters"
              this.emptyParameter
            }}
            @icon="plus"
            @label="discourse_ai.tools.add_parameter"
          />
        </Form>
      </:body>
      <:footer>
        <DButton class="btn-default" @action={{@closeModal}} @label="cancel" />
        <DButton
          class="btn-primary"
          @action={{this.applyChanges}}
          @label="discourse_ai.tools.apply_parameters"
        />
      </:footer>
    </DModal>
  </template>
}
