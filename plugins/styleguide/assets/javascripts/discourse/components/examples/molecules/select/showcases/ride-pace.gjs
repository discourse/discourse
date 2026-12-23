import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

const t = (key) =>
  i18n(`styleguide.sections.select.showcases.ride_pace.${key}`);

export default class RidePaceSelectExample extends Component {
  @tracked guideCount = 0;
  @tracked value = "endurance";

  get event() {
    if (this.guideCount > 0) {
      return i18n(
        "styleguide.sections.select.showcases.ride_pace.guide_count",
        { count: this.guideCount }
      );
    }

    return t("guide_idle");
  }

  get paces() {
    const pace = (id, icon, settings = {}) =>
      selectOption(
        { id, icon, name: t(id) },
        { description: t(`${id}_description`), ...settings }
      );

    return [
      pace("recovery", "far-moon"),
      pace("endurance", "far-clock"),
      pace("tempo", "signal"),
      pace("race", "rocket", { disabled: true }),
      selectOption(
        { id: "guide", name: t("guide") },
        {
          description: t("guide_description"),
          icon: "circle-info",
          onSelect: this.openGuide,
        }
      ),
    ];
  }

  @action
  openGuide() {
    this.guideCount++;
  }

  @action
  update(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @iconField="icon"
      @identifier="sg-ride-pace"
      @onChange={{this.update}}
      @options={{this.paces}}
      @placement="top-start"
      @value={{this.value}}
      @variant="static"
    />

    <output class="styleguide-example__result" data-test-ride-pace-event>
      {{~this.event~}}
    </output>
  </template>
}
