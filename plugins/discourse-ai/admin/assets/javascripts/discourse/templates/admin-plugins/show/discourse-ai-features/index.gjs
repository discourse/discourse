import AiFeatures from "../../../../components/ai-features.gjs";

export default <template>
  <AiFeatures
    @features={{@controller.model}}
    @targetModule={{@controller.features.expandModule}}
  />
</template>
