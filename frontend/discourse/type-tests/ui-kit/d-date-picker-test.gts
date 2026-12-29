import DDatePicker from "discourse/ui-kit/d-date-picker";

declare function onSelect(date: string): void;
declare function onSelectNumber(date: number): void;
declare const date: Date;

const Invocations = <template>
  <DDatePicker @onSelect={{onSelect}} @value="2026-12-01" />
  <DDatePicker
    class="x"
    @containerId="c"
    @maxDate={{date}}
    @minDate={{date}}
    @placeholder="p"
    @value={{date}}
  />
  <DDatePicker />

  {{! @glint-expect-error - onSelect is called with a string }}
  <DDatePicker @onSelect={{onSelectNumber}} />
</template>;

export default Invocations;
