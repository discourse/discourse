import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { get } from "@ember/helper";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";
import {
  implicitValueFor,
  isSingleValueOperator,
} from "../../../lib/workflows/condition-operators.js";
import { operatorOptionsForColumnType, OPERATORS_BY_TYPE } from "./filters.js";

const VALUE_CONTROLS = {
  number: "input-number",
  date: "input-date",
  string: "input",
};

export default class FilterModal extends Component {
  formData = this.args.model.filter ?? {
    columnName: this.args.model.columnName,
    operator:
      OPERATORS_BY_TYPE[this.columnTypeFor(this.args.model.columnName)][0],
    value: null,
  };

  @cached
  get columnOptions() {
    return this.args.model.columns.map(({ name }) => ({ id: name, name }));
  }

  get modalTitle() {
    return i18n(
      this.args.model.filter
        ? "discourse_workflows.data_tables.filter_editor.edit_title"
        : "discourse_workflows.data_tables.filter_editor.add_title"
    );
  }

  @action
  columnTypeFor(name) {
    return this.args.model.columns.find((column) => column.name === name).type;
  }

  @action
  handleColumnChange(previousType, columnName, { set }) {
    const type = this.columnTypeFor(columnName);
    if (type === previousType) {
      return set("columnName", columnName);
    }
    return Promise.all([
      set("columnName", columnName),
      set("operator", OPERATORS_BY_TYPE[type][0]),
      set("value", null),
    ]);
  }

  @action
  async handleSubmit({ columnName, operator, value }) {
    const applied = await this.args.model.onApply({
      columnName,
      operator,
      value: isSingleValueOperator(operator)
        ? implicitValueFor(operator)
        : value,
    });
    if (applied) {
      this.args.closeModal();
    }
  }

  <template>
    <DModal
      class="data-table-filter-modal"
      @closeModal={{@closeModal}}
      @title={{this.modalTitle}}
    >
      <:body>
        <Form
          class="workflows-configurator-form"
          @data={{this.formData}}
          @onSubmit={{this.handleSubmit}}
          as |form transientData|
        >
          {{#let (this.columnTypeFor transientData.columnName) as |columnType|}}
            <form.Field
              @format="full"
              @name="columnName"
              @onSet={{fn this.handleColumnChange columnType}}
              @title={{i18n
                "discourse_workflows.data_tables.filter_editor.column"
              }}
              @type="select"
              @validation="required"
              as |field|
            >
              <field.Control
                @options={{this.columnOptions}}
                @variant="static"
              />
            </form.Field>

            <form.Field
              @format="full"
              @name="operator"
              @title={{i18n
                "discourse_workflows.data_tables.filter_editor.operator"
              }}
              @type="select"
              @validation="required"
              as |field|
            >
              <field.Control
                @options={{operatorOptionsForColumnType columnType}}
                @variant="static"
              />
            </form.Field>

            {{#unless (isSingleValueOperator transientData.operator)}}
              <form.Field
                @format="full"
                @helpText={{if
                  (eq columnType "date")
                  (i18n
                    "discourse_workflows.data_tables.filter_editor.utc_date_hint"
                  )
                }}
                @name="value"
                @title={{i18n
                  "discourse_workflows.data_tables.filter_editor.value"
                }}
                @type={{get VALUE_CONTROLS columnType}}
                @validation="required"
                as |field|
              >
                <field.Control
                  max={{if (eq columnType "date") "9999-12-31"}}
                  step={{if (eq columnType "number") "any"}}
                />
              </form.Field>
            {{/unless}}
          {{/let}}

          <form.Submit
            @label="discourse_workflows.data_tables.filter_editor.apply"
          />
        </Form>
      </:body>
    </DModal>
  </template>
}
