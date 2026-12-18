import { action } from "@ember/object";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import FKBaseControl from "discourse/form-kit/components/fk/control/base";
import DDatePicker from "discourse/ui-kit/d-date-picker";

function formatForInput(date) {
  return date ? moment(date).format("YYYY-MM-DD") : null;
}

export default class FKControlCalendar extends FKBaseControl {
  @service site;

  get containerId() {
    return `${this.args.field.id}-container`;
  }

  get date() {
    return formatForInput(this.args.field.value);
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
    const updatedDate = this.#dateForUpdate();
    updatedDate.setHours(hours, minutes, 0, 0);
    this.args.field.set(updatedDate);
  }

  // Clearing the last segment from the keyboard fires no input or change event
  @action
  commitClear(storedValue, commit, event) {
    const { validity, value } = event.target;
    if (!validity.badInput && !value && storedValue) {
      commit(event);
    }
  }

  // A partially cleared input reports "" with `badInput`, which the setters
  // ignore. If it's left that way, show the stored value again.
  @action
  restoreOnBlur(storedValue, event) {
    if (event.target.validity.badInput) {
      event.target.value = storedValue ?? "";
    }
  }

  @action
  setNativeDate(event) {
    const { validity, value } = event.target;
    if (validity.badInput) {
      return;
    }

    if (value) {
      this.setDate(value);
    } else {
      this.args.field.set(null);
    }
  }

  @action
  setDate(date) {
    // Pikaday clears its selection on Delete, but the field keeps its date.
    if (!date) {
      return;
    }

    const [year, month, day] = date.split("-").map(Number);
    const updatedDate = this.#dateForUpdate();
    // Unlike `new Date(y, m, d)`, keeps years below 100 that occur while typing
    updatedDate.setFullYear(year, month - 1, day);
    updatedDate.setSeconds(0, 0);

    this.args.field.set(updatedDate);
  }

  #dateForUpdate() {
    const date = this.args.field.value;
    if (date instanceof Date) {
      return new Date(date);
    }

    return isBlank(date) ? new Date() : moment(date).toDate();
  }

  <template>
    {{#if this.expandedDatePicker}}
      <DDatePicker
        aria-describedby={{@field.describedBy}}
        aria-invalid={{if @field.error "true"}}
        class="form-kit__control-calendar"
        disabled={{@field.disabled}}
        id={{@field.id}}
        name={{@field.name}}
        @containerId={{this.containerId}}
        @maxDate={{this.maxDate}}
        @minDate={{this.minDate}}
        @onSelect={{this.setDate}}
        @value={{readonly @field.value}}
      />
      <div
        class="date-picker-container"
        id={{this.containerId}}
        inert={{@field.disabled}}
      ></div>
    {{else}}
      <input
        aria-describedby={{@field.describedBy}}
        class="form-kit__control-input form-kit__control-date"
        disabled={{@field.disabled}}
        id={{@field.id}}
        max={{formatForInput this.maxDate}}
        min={{formatForInput this.minDate}}
        name={{@field.name}}
        type="date"
        value={{this.date}}
        {{on "blur" (fn this.restoreOnBlur this.date)}}
        {{on "change" this.setNativeDate}}
        {{on "keyup" (fn this.commitClear this.date this.setNativeDate)}}
      />
    {{/if}}

    {{#if this.includeTime}}
      <input
        class="form-kit__control-input form-kit__control-time"
        disabled={{@field.disabled}}
        step="900"
        type="time"
        value={{this.time}}
        {{on "blur" (fn this.restoreOnBlur this.time)}}
        {{on "input" this.setTime}}
        {{on "keyup" (fn this.commitClear this.time this.setTime)}}
      />
    {{/if}}
  </template>
}
