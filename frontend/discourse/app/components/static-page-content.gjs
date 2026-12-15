import { trustHTML } from "@ember/template";
import PluginOutlet from "discourse/components/plugin-outlet";
import DDecoratedHtml, {
  applyHtmlDecorators,
} from "discourse/ui-kit/d-decorated-html";

function decoratePostBody(element, helper) {
  const cooked = element.querySelector(".cooked");
  if (cooked) {
    applyHtmlDecorators(cooked, helper);
  }
}

export default <template>
  <section class="container">
    <div class="contents clearfix body-page">
      <PluginOutlet @name="above-static" />
      <DDecoratedHtml
        @decorate={{decoratePostBody}}
        @html={{trustHTML @html}}
      />
      <PluginOutlet @name="below-static" />
    </div>
  </section>
</template>
