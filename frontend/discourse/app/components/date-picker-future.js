import DDatePicker from "discourse/ui-kit/d-date-picker";

export default class DatePickerFuture extends DDatePicker {
  _opts() {
    return {
      defaultDate: this.args.defaultDate || moment().add(1, "day").toDate(),
      setDefaultDate: !!this.args.defaultDate,
      minDate: this.args.minDate || moment().toDate(),
    };
  }
}
