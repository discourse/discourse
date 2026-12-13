import type { TOC } from "@ember/component/template-only";
import DDefaultToast from "discourse/float-kit/components/d-default-toast";
import type { ToastComponentArgs } from "discourse/float-kit/lib/constants";

const Positives: TOC<{ Args: ToastComponentArgs }> = <template>
  <DDefaultToast @data={{hash message="Saved"}} />
  <DDefaultToast
    @close={{@close}}
    @isFront={{@isFront}}
    @onProgressComplete={{@onProgressComplete}}
    @progressBarStyle={{@progressBarStyle}}
    @toast={{@toast}}
  />
</template>;

export default Positives;
