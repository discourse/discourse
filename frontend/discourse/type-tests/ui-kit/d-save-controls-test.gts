import DSaveControls from "discourse/ui-kit/d-save-controls";

declare const save: () => Promise<void>;
declare const model: { isSaving: boolean };

const Positives = <template>
  {{! Only the action is required }}
  <DSaveControls @action={{save}} />

  <DSaveControls
    class="extra"
    @action={{save}}
    @model={{model}}
    @saved={{true}}
    @saveDisabled={{false}}
  >
    <span>after</span>
  </DSaveControls>
</template>;

export default Positives;
