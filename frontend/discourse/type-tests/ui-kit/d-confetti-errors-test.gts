import DConfetti from "discourse/ui-kit/d-confetti";

// Each invocation must be rejected; a missing error fails pnpm lint:types.
const Test = <template>
  {{! @glint-expect-error - the burst takes no arguments }}
  <DConfetti @count={{20}} />

  {{! @glint-expect-error - the burst takes no block }}
  <DConfetti>content</DConfetti>
</template>;

export default Test;
