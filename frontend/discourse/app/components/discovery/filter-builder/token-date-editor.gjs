import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { guidFor } from "@ember/object/internals";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import {
  calendarDate,
  MAX_RELATIVE_DATE_AMOUNT,
  RELATIVE_DATE_UNITS,
} from "discourse/components/discovery/filter-builder/helpers";
import withEventValue from "discourse/helpers/with-event-value";
import {
  parseRelativeDate,
  TOPIC_DATE_FILTER,
} from "discourse/lib/filter-query-tokens";
import DButton from "discourse/ui-kit/d-button";
import DDatePicker from "discourse/ui-kit/d-date-picker";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

export default class FilterTokenDateEditor extends Component {
  @service site;

  @tracked amount;
  @tracked calendarReady = false;
  @tracked unit;

  calendarId = `filter-token-calendar-${guidFor(this)}`;
  maxDate = this.args.data.dateType === "absolute_date" ? null : new Date();

  mountCalendar = modifier(() => {
    next(() => {
      if (!this.isDestroying) {
        this.calendarReady = true;
      }
    });
  });

  constructor() {
    super(...arguments);
    const relative = parseRelativeDate(this.args.data.value);
    this.amount = relative?.amount || "";
    this.unit = relative?.unit || "d";
  }

  get maxAmount() {
    return MAX_RELATIVE_DATE_AMOUNT[this.unit] ?? MAX_RELATIVE_DATE_AMOUNT.d;
  }

  get relativeValue() {
    if (/^\d+$/.test(this.amount)) {
      const amount = Number(this.amount);
      if (amount <= this.maxAmount) {
        return amount + (this.unit === "d" ? "" : this.unit);
      }
    }
  }

  get selectedDate() {
    return calendarDate(this.args.data.value)?.format("YYYY-MM-DD") ?? null;
  }

  get unitOptions() {
    const units = TOPIC_DATE_FILTER.test(this.args.data.filterName)
      ? RELATIVE_DATE_UNITS
      : { d: "days" };
    return Object.entries(units).map(([value, unit]) => ({
      value,
      label: i18n(`filter.date_editor.${unit}`, { count: Number(this.amount) }),
    }));
  }

  @action
  applyRelative() {
    if (this.relativeValue) {
      this.commit(this.relativeValue);
    }
  }

  @action
  commit(value) {
    this.args.onCommit(String(value));
  }

  @action
  handleAmountKeydown(event) {
    if (event.key !== "Enter") {
      return;
    }
    event.preventDefault();
    event.stopPropagation();

    this.applyRelative();
  }

  @action
  submitDraft() {
    if (this.amount) {
      this.applyRelative();
    } else if (this.selectedDate) {
      this.commit(this.selectedDate);
    }
  }

  @action
  updateAmount(value) {
    this.amount = value;
  }

  @action
  updateUnit(value) {
    this.unit = value;
  }

  <template>
    <div class="filter-navigation-token__editor --date">
      {{yield this.submitDraft}}

      {{#if (eq @data.dateType "date")}}
        <section class="filter-navigation-token__date-section">
          <h3 class="filter-navigation-token__date-heading">
            {{i18n "filter.date_editor.relative"}}
          </h3>
          <div class="filter-navigation-token__relative-controls">
            <input
              aria-label={{i18n "filter.date_editor.amount"}}
              class="filter-navigation-token__relative-amount"
              inputmode="numeric"
              max={{this.maxAmount}}
              min="0"
              placeholder="14"
              type="number"
              value={{this.amount}}
              {{on "input" (withEventValue this.updateAmount)}}
              {{on "keydown" this.handleAmountKeydown}}
              {{dAutoFocus selectText=true}}
            />
            <DNativeSelect
              aria-label={{i18n "filter.date_editor.unit"}}
              disabled={{eq this.unitOptions.length 1}}
              @includeNone={{false}}
              @onChange={{this.updateUnit}}
              @value={{this.unit}}
              as |select|
            >
              {{#each this.unitOptions as |unit|}}
                <select.Option
                  @value={{unit.value}}
                >{{unit.label}}</select.Option>
              {{/each}}
            </DNativeSelect>
            <DButton
              class="btn-default"
              @action={{this.applyRelative}}
              @disabled={{not this.relativeValue}}
              @icon="check"
              @title="filter.date_editor.apply"
            />
          </div>
        </section>
      {{/if}}

      <section class="filter-navigation-token__date-section">
        <h3 class="filter-navigation-token__date-heading">
          {{i18n "filter.date_editor.specific_date"}}
        </h3>
        {{#unless this.site.mobileView}}
          <div
            class="filter-navigation-token__calendar date-picker-container"
            id={{this.calendarId}}
            {{this.mountCalendar}}
          ></div>
        {{/unless}}
        {{! the picker looks its container up by id, so it must be in the document first }}
        {{#if (or this.site.mobileView this.calendarReady)}}
          {{! on desktop the inline calendar is the control; the field stays for screen readers }}
          <DDatePicker
            class={{dConcatClass
              "filter-navigation-token__date-input"
              (unless this.site.mobileView "sr-only")
            }}
            @containerId={{unless this.site.mobileView this.calendarId}}
            @maxDate={{this.maxDate}}
            @onSelect={{this.commit}}
            @value={{readonly this.selectedDate}}
          />
        {{/if}}
      </section>
    </div>
  </template>
}
