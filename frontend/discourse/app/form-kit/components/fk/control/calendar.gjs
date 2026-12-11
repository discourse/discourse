import { action } from "@ember/object";
import { service } from "@ember/service";
import FKBaseControl from "discourse/form-kit/components/fk/control/base";
import DDatePicker from "discourse/ui-kit/d-date-picker";

export default class FKControlCalendar extends FKBaseControl {
  static controlType = "calendar";

  @service site;

  get containerId() {
    return `${this.args.field.name}-container`;
  }

  get time() {
    return this.args.field.value
      ? moment(this.args.field.value).format("HH:mm")
      : null;
  }

  get includeTime() {
    return this.args.includeTime ?? true;
  }

  get minDate() {
    return this.args.field.rules?.dateAfterOrEqual?.date;
  }

  get maxDate() {
    return this.args.field.rules?.dateBeforeOrEqual?.date;
  }

  get expandedDatePicker() {
    return (
      (this.args.expandedDatePickerOnDesktop ?? true) && this.site.desktopView
    );
  }

  @action
  setTime(event) {
    const { validity, value } = event.target;
    if (validity.badInput) {
      return;
    }

    const [hours, minutes] = value ? value.split(":").map(Number) : [0, 0];
    const updatedDate = new Date(this.args.field.value ?? Date.now());
    updatedDate.setHours(hours, minutes, 0, 0);
    this.args.field.set(updatedDate);
  }

  // A partially cleared input reports "" with `badInput` while a segment is
  // being retyped. That's ignored, and the stored value is shown again on blur.
  @action
  restoreValue(value, event) {
    if (event.target.validity.badInput) {
      event.target.value = value ?? "";
    }
  }

  @action
  setNativeDate(event) {
    if (!event.target.validity.badInput) {
      this.setDate(event.target.value);
    }
  }

  @action
  setDate(date) {
    if (!date) {
      this.args.field.set(null);
      return;
    }

    let [year, month, day] = date.split("-").map(Number);
    month -= 1;

    const updatedDate = new Date(year, month, day);
    const currentDate = this.args.field.value || new Date();

    updatedDate.setHours(
      currentDate.getHours(),
      currentDate.getMinutes(),
      0,
      0
    );

    this.args.field.set(updatedDate);
  }

  @action
  formatForInput(date) {
    return date ? moment(date).format("YYYY-MM-DD") : null;
  }

  <template>
    {{#if this.expandedDatePicker}}
      <DDatePicker
        aria-describedby={{@field.describedBy}}
        aria-invalid={{if @field.error "true"}}
        class="form-kit__control-calendar"
        id={{@field.id}}
        name={{@field.name}}
        @containerId={{this.containerId}}
        @maxDate={{this.maxDate}}
        @minDate={{this.minDate}}
        @onSelect={{this.setDate}}
        @value={{readonly @field.value}}
      />
      <div class="date-picker-container" id={{this.containerId}}></div>
    {{else}}
      <input
        aria-describedby={{@field.describedBy}}
        class="form-kit__control-input form-kit__control-date"
        disabled={{@field.disabled}}
        id={{@field.id}}
        max={{this.formatForInput this.maxDate}}
        min={{this.formatForInput this.minDate}}
        name={{@field.name}}
        type="date"
        value={{this.formatForInput @field.value}}
        {{on "blur" (fn this.restoreValue (this.formatForInput @field.value))}}
        {{on "change" this.setNativeDate}}
      />
    {{/if}}

    {{#if this.includeTime}}
      <input
        class="form-kit__control-input form-kit__control-time"
        disabled={{@field.disabled}}
        step="900"
        type="time"
        value={{this.time}}
        {{on "blur" (fn this.restoreValue this.time)}}
        {{on "input" this.setTime}}
      />
    {{/if}}
  </template>
}
