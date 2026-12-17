import ReviewableNav from "discourse/components/reviewable/nav";
import ReviewableSettings from "discourse/components/reviewable/settings";

export default <template>
  <ReviewableNav />
  <ReviewableSettings @settings={{@model}} />
</template>
