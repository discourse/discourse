import lazyComponent from "../lib/lazy-component.gjs";

const AiBotDockedComposer = lazyComponent(
  () => import("./ai-bot-docked-composer.gjs")
);

const AiBotDockedComposerOutlet = <template>
  {{#if @outletArgs.model.is_bot_pm}}
    <AiBotDockedComposer @outletArgs={{@outletArgs}} />
  {{/if}}
</template>;

export default AiBotDockedComposerOutlet;
