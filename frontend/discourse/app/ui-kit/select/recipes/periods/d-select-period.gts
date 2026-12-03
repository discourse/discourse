import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import type { TOC } from "@ember/component/template-only";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { periodDateRange, periodName } from "discourse/helpers/period-title";
import DSelect, {
  type DSelectSignature,
} from "discourse/ui-kit/select/d-select";
import type { SelectRecipeArgs } from "discourse/ui-kit/select/recipes/-internals/recipe-args";
import type {
  SelectRecord,
  SelectTexts,
  SelectValue,
} from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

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
    | "texts"
  > &
    SelectRecipeArgs & {
      /** The held period's key, one of the site's periods such as `monthly`. */
      value?: string | null;
      /** Receives the picked period's key. */
      onChange?: (period: string) => void;
      /** Ends each period's dates yesterday rather than today, for lists counted in whole days. */
      fullDay?: boolean;
    };
  Element: HTMLElement;
}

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
 * period is described by the dates it covers. There is always a period, so the field can't be
 * emptied.
 */
export default class DSelectPeriod extends Component<DSelectPeriodSignature> {
  @service declare site: { periods: string[] };

  /** The picker's texts; the engine's own wording covers the rest. */
  kindTexts: SelectTexts = {
    ariaLabel: i18n("period_chooser.aria_label"),
  };

  /** The site's periods, in the order the site lists them. */
  @cached
  get options(): PeriodRecord[] {
    const fullDay = this.args.fullDay;
    return this.site.periods.map((period) => ({
      id: period,
      name: periodName(period),
      dates: periodDateRange(period, { fullDay }),
    }));
  }

  get legacyKind() {
    return this.args.legacyKind ?? "period-chooser";
  }

  @action
  onChange(value: SelectValue) {
    // The field can't be emptied, so a change always holds one period's key.
    this.args.onChange?.(value as string);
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
      @icon="calendar-days"
      @id={{@id}}
      @identifier={{@identifier}}
      @instanceContext={{@instanceContext}}
      @invalid={{@invalid}}
      @kind="select-period"
      @kindContext={{hash fullDay=@fullDay}}
      @kindTexts={{this.kindTexts}}
      @legacyKind={{this.legacyKind}}
      @onChange={{this.onChange}}
      @options={{this.options}}
      @selectedIcon="check"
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
