import { i18n } from "discourse-i18n";
import ElementsSelectExample from "../../examples/molecules/select/showcases/elements.gjs";
import elementsSource from "../../examples/molecules/select/showcases/elements?source=file";
import EquipmentSelectExample from "../../examples/molecules/select/showcases/equipment.gjs";
import equipmentSource from "../../examples/molecules/select/showcases/equipment?source=file";
import FrameColorsSelectExample from "../../examples/molecules/select/showcases/frame-colors.gjs";
import frameColorsSource from "../../examples/molecules/select/showcases/frame-colors?source=file";
import MedalsSelectExample from "../../examples/molecules/select/showcases/medals.gjs";
import medalsSource from "../../examples/molecules/select/showcases/medals?source=file";
import RideBagSelectExample from "../../examples/molecules/select/showcases/ride-bag.gjs";
import rideBagSource from "../../examples/molecules/select/showcases/ride-bag?source=file";
import RidePaceSelectExample from "../../examples/molecules/select/showcases/ride-pace.gjs";
import ridePaceSource from "../../examples/molecules/select/showcases/ride-pace?source=file";
import SensorsSelectExample from "../../examples/molecules/select/showcases/sensors.gjs";
import sensorsSource from "../../examples/molecules/select/showcases/sensors?source=file";
import TrailsSelectExample from "../../examples/molecules/select/showcases/trails.gjs";
import trailsSource from "../../examples/molecules/select/showcases/trails?source=file";
import StyleguideExample from "../../styleguide-example.gjs";

/**
 * Pickers built from `DSelect` for made-up subjects. Each one teaches a way to build a picker,
 * and its note names the recipe or component to use for the real Discourse equivalent, so the
 * example is never copied in its place.
 */
const SHOWCASES = [
  ["equipment", EquipmentSelectExample, equipmentSource],
  ["trails", TrailsSelectExample, trailsSource],
  ["ride_bag", RideBagSelectExample, rideBagSource],
  ["ride_pace", RidePaceSelectExample, ridePaceSource],
  ["frame_colors", FrameColorsSelectExample, frameColorsSource],
  ["elements", ElementsSelectExample, elementsSource],
  ["sensors", SensorsSelectExample, sensorsSource],
  ["medals", MedalsSelectExample, medalsSource],
].map(([key, component, code]) => {
  const t = (name) => `styleguide.sections.select.showcases.${key}.${name}`;
  return { key, component, code, t };
});

const SelectShowcases = <template>
  {{#each SHOWCASES key="key" as |showcase|}}
    <StyleguideExample
      data-test-select-showcase={{showcase.key}}
      @code={{showcase.code}}
      @description={{i18n (showcase.t "description")}}
      @title={{i18n (showcase.t "title")}}
      @tryThis={{i18n (showcase.t "try_this")}}
    >
      <div class="select-showcases__control">
        <showcase.component />
      </div>
    </StyleguideExample>
  {{/each}}
</template>;

export default SelectShowcases;
