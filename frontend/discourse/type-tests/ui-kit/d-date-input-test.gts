import type { Moment } from "moment";
import DDateInput, { type DDateInputDate } from "discourse/ui-kit/d-date-input";

declare const date: Moment;
declare function onChange(date: DDateInputDate | null): void;

const Positives = <template>
  {{! Every arg is optional }}
  <DDateInput />

  <DDateInput @date="2019-01-29" />
  <DDateInput @date={{null}} />
  <DDateInput
    class="date"
    @ariaLabel="Date"
    @containerId="container"
    @date={{date}}
    @format="DD/MM/YYYY"
    @id="wrapper"
    @inputId="date"
    @name="date"
    @onChange={{onChange}}
    @placeholder="From"
    @relativeDate={{date}}
    @tabindex={{1}}
    @useGlobalPickerContainer={{true}}
    @useNativePicker={{false}}
  />
</template>;

export default Positives;
