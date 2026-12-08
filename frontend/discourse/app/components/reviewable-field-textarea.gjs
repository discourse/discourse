import { Textarea } from "@ember/component";

const ReviewableFieldTextarea = <template>
  <Textarea
    class="reviewable-input-textarea"
    @value={{@value}}
    {{on "change" @valueChanged}}
  />
</template>;

export default ReviewableFieldTextarea;
