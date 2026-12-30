import { concat } from "@ember/helper";
import StaticPageContent from "discourse/components/static-page-content";
import WatchRead from "discourse/components/watch-read";
import bodyClass from "discourse/helpers/body-class";

export default <template>
  {{bodyClass (concat "static-" @controller.model.path)}}

  <WatchRead>
    <StaticPageContent @html={{@controller.model.html}} />
  </WatchRead>
</template>
