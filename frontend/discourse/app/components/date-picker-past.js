import DDatePicker from "discourse/ui-kit/d-date-picker";

export default class DatePickerPast extends DDatePicker {
  _opts() {
    return {
      defaultDate: this.args.defaultDate
        ? moment(this.args.defaultDate, "YYYY-MM-DD").toDate()
        : new Date(),
      setDefaultDate: !!this.args.defaultDate,
      maxDate: new Date(),
    };
  }
}
