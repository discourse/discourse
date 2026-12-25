import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

const SuggestedEditsStaleWarning = <template>
  <div class="suggested-edits-stale-warning alert alert-warning" tabindex="-1">
    <span>{{i18n "discourse_suggested_edits.review.stale_warning"}}</span>
    <DButton
      class="btn-flat btn-small"
      @action={{@onDismiss}}
      @disabled={{@disabled}}
      @label="discourse_suggested_edits.review.discard"
    />
  </div>
</template>;

export default SuggestedEditsStaleWarning;
