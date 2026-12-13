import type { TOC } from "@ember/component/template-only";
import DDefaultToast from "discourse/float-kit/components/d-default-toast";
import type { ToastComponentArgs } from "discourse/float-kit/lib/constants";

const Negatives: TOC<{ Args: ToastComponentArgs }> = <template>
  {{! @glint-expect-error - a toast instance requires the progress completion handler }}
  <DDefaultToast
    @close={{@close}}
    @isFront={{@isFront}}
    @progressBarStyle={{@progressBarStyle}}
    @toast={{@toast}}
  />
</template>;

export default Negatives;
