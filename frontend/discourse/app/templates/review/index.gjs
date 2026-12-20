import ReviewIndex from "discourse/components/reviewable/index";
import ReviewableNav from "discourse/components/reviewable/nav";
import ReviewableUnknownTypes from "discourse/components/reviewable/unknown-types";

export default <template>
  <ReviewableNav />
  <ReviewableUnknownTypes @controller={{@controller}} />
  <ReviewIndex @controller={{@controller}} />
</template>
