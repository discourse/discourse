import DPopupInputTip from "discourse/ui-kit/d-popup-input-tip";

declare const validation: {
  failed: boolean;
  reason: string;
  lastShownAt: number | null;
};

const Positives = <template>
  <DPopupInputTip @validation={{validation}} />
  <DPopupInputTip class="x" @validation={{null}} />
</template>;

export default Positives;
