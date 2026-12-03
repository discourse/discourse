import Component from "@glimmer/component";
import { action } from "@ember/object";
import Form from "discourse/components/form";
import DButton from "discourse/ui-kit/d-button";
import type { DDateTimeInputDate } from "discourse/ui-kit/d-date-time-input";
import DModal from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

declare const moment: typeof import("moment");

/** What the period picker hands its custom range dialog. */
export interface CustomRangeModalModel {
  /** The dialog's title. */
  title: string;
  /** The label of the button that applies the range. */
  applyLabel: string;
  /** The range the fields start from. */
  startDate?: DDateTimeInputDate | null;
  endDate?: DDateTimeInputDate | null;
  /** Receives the applied range. */
  onApply: (startDate: DDateTimeInputDate, endDate: DDateTimeInputDate) => void;
}

interface CustomRangeModalSignature {
  Args: {
    model: CustomRangeModalModel;
    closeModal: () => void;
  };
}

/** The range as the date fields hold it, `YYYY-MM-DD`. */
interface RangeData {
  start?: string;
  end?: string;
}

/** What the form hands its validator to report an error on a field. */
interface RangeErrors {
  addError: (name: string, error: { title: string; message: string }) => void;
  removeError: (name: string) => void;
}

/** A date as a date field holds it. */
function fieldDate(date?: DDateTimeInputDate | null): string | undefined {
  return date
    ? moment(date as import("moment").MomentInput).format("YYYY-MM-DD")
    : undefined;
}

/** Asks for the first and last day of a custom period. */
export default class CustomRangeModal extends Component<CustomRangeModalSignature> {
  data: RangeData = {
    start: fieldDate(this.args.model.startDate),
    end: fieldDate(this.args.model.endDate),
  };

  #formApi?: { submit(): void };

  @action
  registerApi(api: { submit(): void }) {
    this.#formApi = api;
  }

  @action
  submit() {
    this.#formApi?.submit();
  }

  @action
  validate(data: RangeData, { addError, removeError }: RangeErrors) {
    // Both are `YYYY-MM-DD`, so they compare as strings.
    if (data.start && data.end && data.end < data.start) {
      addError("end", {
        title: i18n("period_chooser.custom_range_end"),
        message: i18n("period_chooser.custom_range_order"),
      });
    } else {
      removeError("end");
    }
  }

  @action
  apply(data: RangeData) {
    this.args.model.onApply(moment(data.start), moment(data.end));
    this.args.closeModal();
  }

  <template>
    <DModal
      class="d-select-period-custom-range"
      @closeModal={{@closeModal}}
      @title={{@model.title}}
    >
      <:body>
        {{! @glint-expect-error: the form component has no types for its yielded fields }}
        <Form
          @data={{this.data}}
          @onRegisterApi={{this.registerApi}}
          @onSubmit={{this.apply}}
          @validate={{this.validate}}
          as |form|
        >
          <form.Row as |row|>
            <row.Col @size={{6}}>
              <form.Field
                @format="full"
                @name="start"
                @title={{i18n "period_chooser.custom_range_start"}}
                @type="input-date"
                @validation="required"
                as |field|
              >
                <field.Control />
              </form.Field>
            </row.Col>
            <row.Col @size={{6}}>
              <form.Field
                @format="full"
                @name="end"
                @title={{i18n "period_chooser.custom_range_end"}}
                @type="input-date"
                @validation="required"
                as |field|
              >
                <field.Control />
              </form.Field>
            </row.Col>
          </form.Row>
        </Form>
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.submit}}
          @translatedLabel={{@model.applyLabel}}
        />
      </:footer>
    </DModal>
  </template>
}
