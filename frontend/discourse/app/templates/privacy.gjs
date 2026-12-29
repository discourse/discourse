import StaticPageContent from "discourse/components/static-page-content";
import bodyClass from "discourse/helpers/body-class";

export default <template>
  {{bodyClass "static-privacy"}}

  <StaticPageContent @html={{@controller.model.html}} />
</template>
