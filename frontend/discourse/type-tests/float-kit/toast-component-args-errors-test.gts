import type { TOC } from "@ember/component/template-only";
import DDefaultToast from "discourse/float-kit/components/d-default-toast";
import type { ToastComponentArgs } from "discourse/float-kit/lib/constants";

const Negatives: TOC<{ Args: ToastComponentArgs }> = <template>
  {{! @glint-expect-error - progress completion must be handled even when the progress bar is hidden }}
  <DDefaultToast
    @close={{@close}}
    @isFront={{@isFront}}
    @progressBarStyle={{@progressBarStyle}}
    @toast={{@toast}}
  />
</template>;

export default Negatives;
