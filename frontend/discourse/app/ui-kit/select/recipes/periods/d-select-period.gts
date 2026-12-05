import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import type { TOC } from "@ember/component/template-only";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import {
  periodBounds,
  periodDateRange,
  periodName,
} from "discourse/helpers/period-title";
import type ModalService from "discourse/services/modal";
import type { DDateTimeInputDate } from "discourse/ui-kit/d-date-time-input";
import DSelect, {
  type DSelectSignature,
} from "discourse/ui-kit/select/d-select";
import type { SelectRecipeArgs } from "discourse/ui-kit/select/recipes/-internals/recipe-args";
import {
  renderSelectText,
  type SelectChange,
  type SelectCoreTextKey,
  selectOption,
  type SelectOptionLike,
  type SelectRecord,
  type SelectTexts,
  type SelectValue,
} from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";
import CustomRangeModal from "./-internals/custom-range-modal.gts";

/** A date a custom range starts or ends on: a moment, or a date string. */
type PeriodDate = DDateTimeInputDate | string;

/** The period picker's arguments. */
interface DSelectPeriodSignature {
  Args: Pick<
    DSelectSignature["Args"],
    | "ariaLabelledBy"
    | "ariaRequired"
    | "describedBy"
    | "disabled"
    | "id"
    | "invalid"
    | "legacyKind"
  > &
    SelectRecipeArgs & {
      /** The held period's key, one of the site's periods such as `monthly`. */
      value?: string | null;
      /** Receives the picked period's key. */
      onChange?: (period: string) => void;
      /** Ends each period's dates yesterday rather than today, for lists counted in whole days. */
      fullDay?: boolean;
      /** The periods offered, in order. Defaults to the site's periods. */
      periods?: readonly string[];
      /**
       * Shows the dates each period covers, and a calendar on the trigger. Defaults to `true`; pass
       * `false` where the period is kept for later, such as a default, and its dates would change.
       */
      showDates?: boolean;
      /**
       * Offers a Custom row after the periods. Choosing it asks for a range in a dialog, which
       * this receives; the caller then holds `custom` with the range as `startDate`/`endDate`.
       */
      onCustomRange?: (
        startDate: DDateTimeInputDate,
        endDate: DDateTimeInputDate
      ) => void;
      /**
       * The range a held `custom` period covers. Without a held custom range, the dialog starts
       * from these dates when given, and from the held period's otherwise.
       */
      startDate?: PeriodDate | null;
      endDate?: PeriodDate | null;
      /**
       * The picker's texts, over its defaults: the engine's, and the custom range dialog's
       * `customRangeTitle` and `customRangeApply`.
       */
      texts?: SelectTexts<
        SelectCoreTextKey | "customRangeTitle" | "customRangeApply"
      >;
    };
  Element: HTMLElement;
}

const ALL_TIME = "all";
const CUSTOM = "custom";

/** A period as the list shows it. */
interface PeriodRecord extends SelectRecord {
  /** The period's key, which is the value. */
  id: string;
  /** The period's name, such as "Month". */
  name: string;
  /** The dates the period covers, such as "Nov 1 – Dec 1"; empty for all time. */
  dates: string;
}

/** The dates a listed period covers. */
function datesOf(record: SelectRecord): string {
  return (record as PeriodRecord).dates;
}

/** A period's name, then the dates it covers when it has any. */
const PeriodLabel: TOC<{ Args: { name: string; dates: string } }> = <template>
  <span class="d-select-period__name">{{@name}}</span>
  {{#if @dates}}
    <span class="d-select-period__dates">{{@dates}}</span>
  {{/if}}
</template>;

/**
 * Picks the period a list of topics or users is counted over, from the site's periods. Each
 * period is described by the dates it covers, unless `@showDates` is false. There is always a
 * period, so the field can't be emptied.
 */
export default class DSelectPeriod extends Component<DSelectPeriodSignature> {
  @service declare modal: ModalService;
  @service declare site: { periods: string[] };

  /** The picker's texts; the engine's own wording covers the rest. */
  kindTexts: SelectTexts = {
    ariaLabel: i18n("period_chooser.aria_label"),
    customRangeTitle: i18n("period_chooser.custom_range_title"),
    customRangeApply: i18n("period_chooser.custom_range_apply"),
  };

  /** The offered periods, in order, then Custom when the caller takes a range. */
  @cached
  get options(): SelectOptionLike<PeriodRecord>[] {
    const { fullDay, showDates = true } = this.args;
    const options: SelectOptionLike<PeriodRecord>[] = (
      this.args.periods ?? this.site.periods
    ).map((period) =>
      selectOption(
        {
          id: period,
          name: periodName(period),
          dates: showDates ? periodDateRange(period, { fullDay }) : "",
        },
        { divider: period === ALL_TIME ? "after" : undefined }
      )
    );

    if (this.args.onCustomRange) {
      const { startDate, endDate } = this.args;
      const held = this.args.value === CUSTOM;
      options.push(
        selectOption(
          {
            id: CUSTOM,
            name: periodName(CUSTOM),
            dates: held ? periodDateRange(CUSTOM, { startDate, endDate }) : "",
          },
          // Without a range, choosing it opens a dialog to pick one.
          {
            divider: "before",
            label: held ? undefined : i18n("period_chooser.custom_range"),
          }
        )
      );
    }

    return options;
  }

  get legacyKind() {
    return this.args.legacyKind ?? "period-chooser";
  }

  @action
  onChange(value: SelectValue) {
    // Custom isn't held until its range is applied, which the caller learns from `onCustomRange`.
    if (value !== CUSTOM) {
      // The field can't be emptied, so a change always holds one period's key.
      this.args.onChange?.(value as string);
    }
  }

  /** Picking Custom, held or not, asks for its range. */
  @action
  onSelect(value: SelectValue, _record: unknown, change: SelectChange) {
    const onCustomRange = this.args.onCustomRange;
    if (value !== CUSTOM || !onCustomRange) {
      return;
    }

    const from = this.#rangeToStartFrom();
    this.modal.show(CustomRangeModal, {
      model: {
        title: renderSelectText(change.config, "customRangeTitle"),
        applyLabel: renderSelectText(change.config, "customRangeApply"),
        startDate: from?.start,
        endDate: from?.finish,
        onApply: onCustomRange,
      },
    });
  }

  /** The caller's range when it gives one, else the held period's. */
  #rangeToStartFrom(): {
    start: DDateTimeInputDate;
    finish: DDateTimeInputDate;
  } | null {
    const { startDate, endDate } = this.args;
    if (startDate && endDate) {
      return periodBounds(CUSTOM, { startDate, endDate });
    }
    return periodBounds(this.args.value, { fullDay: this.args.fullDay });
  }

  <template>
    <DSelect
      class="d-select-period"
      ...attributes
      @ariaLabelledBy={{@ariaLabelledBy}}
      @ariaRequired={{@ariaRequired}}
      @clearMode="never"
      @describedBy={{@describedBy}}
      @descriptionField="dates"
      @disabled={{@disabled}}
      @icon={{if (eq @showDates false) undefined "calendar-days"}}
      @id={{@id}}
      @identifier={{@identifier}}
      @instanceContext={{@instanceContext}}
      @invalid={{@invalid}}
      @kind="select-period"
      @kindContext={{hash fullDay=@fullDay}}
      @kindTexts={{this.kindTexts}}
      @legacyKind={{this.legacyKind}}
      @onChange={{this.onChange}}
      @onSelect={{this.onSelect}}
      @options={{this.options}}
      @selectedIcon={{@selectedIcon}}
      @texts={{@texts}}
      @value={{@value}}
      @variant="static"
    >
      <:selection as |option|>
        <PeriodLabel @dates={{datesOf option.record}} @name={{option.label}} />
      </:selection>
    </DSelect>
  </template>
}
