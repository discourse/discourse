import DConfetti from "discourse/ui-kit/d-confetti";

// Keep this file free of glint-expect-error: one anywhere hides every other error in the file.
const Test = <template>
  {{! Takes no arguments }}
  <DConfetti />

  {{! Attributes land on the div }}
  <DConfetti class="celebration" data-burst="first" />
</template>;

export default Test;
