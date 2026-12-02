import DRadioButton from "discourse/ui-kit/d-radio-button";

declare const select: (value: string) => void;

const Positives = <template>
  <DRadioButton @value="a" />

  <DRadioButton
    class="extra"
    @disabled={{false}}
    @id="radio-a"
    @name="group"
    @onChange={{select}}
    @selection={{null}}
    @value="a"
  />
</template>;

export default Positives;
