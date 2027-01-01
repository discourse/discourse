import type { TOC } from "@ember/component/template-only";
import DDefaultToast from "discourse/float-kit/components/d-default-toast";
import type { ToastComponentArgs } from "discourse/float-kit/lib/constants";

const Negatives: TOC<{ Args: ToastComponentArgs }> = <template>
  {{! @glint-expect-error - a toast instance requires the progress bar style }}
  <DDefaultToast @close={{@close}} @isFront={{@isFront}} @toast={{@toast}} />
</template>;

export default Negatives;
