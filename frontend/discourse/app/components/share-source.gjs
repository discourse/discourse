import { concat } from "@ember/helper";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

const ShareSource = <template>
  <DButton
    class={{dConcatClass
      "btn-default"
      (concat "share-" @source.id)
      (if @source.disabled "disabled")
    }}
    ...attributes
    aria-disabled={{if @source.disabled "true"}}
    @action={{fn @action @source}}
    @icon={{or @source.icon @source.htmlIcon}}
    @translatedTitle={{if
      @source.disabled
      (i18n "share.private_context")
      @source.title
    }}
  />
</template>;

export default ShareSource;
