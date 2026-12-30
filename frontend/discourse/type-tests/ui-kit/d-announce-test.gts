import dAnnounce from "discourse/ui-kit/modifiers/d-announce";

declare const message: string;
declare const attempt: number;

const Positives = <template>
  {{! Minimal: mount/unmount announcement with default polite priority. }}
  <div {{dAnnounce}}>Saved</div>

  {{! Every named arg. }}
  <div
    {{dAnnounce
      clearDelay=3000
      enabled=true
      key=attempt
      priority="assertive"
      watch=message
    }}
  >
    {{message}}
  </div>

  {{! Works on any Element, not just HTMLElement. }}
  <p {{dAnnounce priority="polite"}}>{{message}}</p>
</template>;

const Negatives = <template>
  {{! @glint-expect-error - priority must be polite or assertive }}
  <div {{dAnnounce priority="urgent"}}>Error</div>

  {{! @glint-expect-error - enabled must be a boolean }}
  <div {{dAnnounce enabled="yes"}}>Error</div>

  {{! @glint-expect-error - clearDelay must be a number }}
  <div {{dAnnounce clearDelay="2000"}}>Error</div>

  {{! @glint-expect-error - unknown named args are rejected }}
  <div {{dAnnounce mode="assertive"}}>Error</div>

  {{! @glint-expect-error - positional args are rejected }}
  <div {{dAnnounce message}}>Error</div>
</template>;

export { Negatives, Positives };
