import { action } from "@ember/object";
import { service } from "@ember/service";
import { isBlank } from "@ember/utils";
import FKBaseControl from "discourse/form-kit/components/fk/control/base";
import DDatePicker from "discourse/ui-kit/d-date-picker";

// FormKit's date rules and date edits expect an unsigned year.
const EARLIEST_EXPANDED_DATE = new Date("0000-01-01T00:00:00");

function formatForInput(date) {
  return date ? moment(date).format("YYYY-MM-DD") : null;
}

export default class FKControlCalendar extends FKBaseControl {
  static controlType = "calendar";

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

  get expandedMinDate() {
    const minDate = this.minDate;
    return minDate >= EARLIEST_EXPANDED_DATE ? minDate : EARLIEST_EXPANDED_DATE;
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

  // Clearing the last segment from the keyboard fires no input or change
  // event, so a full clear is committed on keyup and blur
  @action
  commitClear(storedValue, commit, event) {
    const input = event.target;

    if (input.validity.badInput || input.value || !storedValue) {
      return;
    }

    // Browsers also show an empty input for unsupported values like year zero.
    const probe = input.cloneNode();
    probe.value = storedValue;
    if (probe.value) {
      commit(event);
    }
  }

  // While a segment is being retyped, the input reports "" with `badInput`,
  // which the setters ignore. If it's left that way, show the stored value.
  @action
  syncOnBlur(storedValue, commit, event) {
    if (event.target.validity.badInput) {
      event.target.value = storedValue ?? "";
    } else {
      this.commitClear(storedValue, commit, event);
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
        @minDate={{this.expandedMinDate}}
        @onSelect={{this.setDate}}
        @scopeKeyboardInput={{true}}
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
        {{on "blur" (fn this.syncOnBlur this.date this.setNativeDate)}}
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
        {{on "blur" (fn this.syncOnBlur this.time this.setTime)}}
        {{on "input" this.setTime}}
        {{on "keyup" (fn this.commitClear this.time this.setTime)}}
      />
    {{/if}}
  </template>
}
