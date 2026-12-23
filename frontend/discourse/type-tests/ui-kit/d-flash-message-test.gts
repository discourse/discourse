import type { TrustedHTML } from "@ember/template";
import { expectTypeOf } from "expect-type";
import DFlashMessage, {
  type FlashAnnounce,
  type FlashType,
} from "discourse/ui-kit/d-flash-message";

declare const htmlMessage: TrustedHTML;
declare const attempt: number;

expectTypeOf<FlashType>().toEqualTypeOf<
  "success" | "error" | "warning" | "info"
>();
expectTypeOf<FlashAnnounce>().toEqualTypeOf<"polite" | "assertive" | boolean>();

const Positives = <template>
  <DFlashMessage @flash="Plain text" @type="error" />
  <DFlashMessage @announce={{true}} @flash={{htmlMessage}} />
  <DFlashMessage
    class="custom-alert"
    @announce="assertive"
    @announceKey={{attempt}}
    @flash="Repeated error"
    @type="warning"
  />
  <DFlashMessage @announce={{false}} @flash="Quiet" @type="info" />
</template>;

const Negatives = <template>
  {{! @glint-expect-error - @announce only accepts boolean, polite, or assertive }}
  <DFlashMessage @announce="urgent" @flash="Error" />

  {{! @glint-expect-error - @type must be a FlashType }}
  <DFlashMessage @flash="Error" @type="danger" />

  {{! @glint-expect-error - @flash must be string or TrustedHTML }}
  <DFlashMessage @flash={{123}} />
</template>;

export { Negatives, Positives };
