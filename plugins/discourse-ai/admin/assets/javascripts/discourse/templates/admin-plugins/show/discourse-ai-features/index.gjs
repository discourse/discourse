import AiFeatures from "../../../../components/ai-features.gjs";

export default <template>
  <AiFeatures
    @embedded={{@controller.inFeature}}
    @features={{@controller.model}}
    @targetModule={{@controller.features.expandModule}}
  />
</template>
