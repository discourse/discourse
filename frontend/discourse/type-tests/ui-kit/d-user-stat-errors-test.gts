import type { TrustedHTML } from "@ember/template";
import DUserStat from "discourse/ui-kit/d-user-stat";

declare const formatted: string;
declare const markup: TrustedHTML;

const Negatives = <template>
  {{! @glint-expect-error - the default number type takes a number }}
  <DUserStat @label="a" @value={{formatted}} />

  {{! @glint-expect-error - the number type takes a number }}
  <DUserStat @label="a" @type="number" @value={{markup}} />

  {{! @glint-expect-error - the duration type takes a number of seconds }}
  <DUserStat @label="a" @type="duration" @value={{formatted}} />
</template>;

export default Negatives;
