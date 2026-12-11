import type { Moment } from "moment";
import DDateInput, { type DDateInputDate } from "discourse/ui-kit/d-date-input";

declare const date: Moment;
declare function onChange(date: DDateInputDate | null): void;

const Positives = <template>
  {{! Every arg is optional }}
  <DDateInput />

  <DDateInput
    aria-describedby="hint"
    @ariaLabel="Date"
    @date="2019-01-29"
    @inputId="date"
    @name="date"
    @onChange={{onChange}}
    @placeholder="From"
  />
  <DDateInput
    @date={{date}}
    @relativeDate={{date}}
    @useGlobalPickerContainer={{true}}
  />
  <DDateInput @containerId="container" @date={{null}} @id="wrapper" />
  <DDateInput @format="DD/MM/YYYY" @tabindex={{1}} @useNativePicker={{false}} />
</template>;

export default Positives;
