import DDefaultToast from "discourse/float-kit/components/d-default-toast";

declare const shown: boolean;

const Negatives = <template>
  {{! @glint-expect-error - a progress bar needs its registration callback }}
  <DDefaultToast @showProgressBar={{true}} />

  {{! @glint-expect-error - a flag that may be true needs the callback too }}
  <DDefaultToast @showProgressBar={{shown}} />
</template>;

export default Negatives;
