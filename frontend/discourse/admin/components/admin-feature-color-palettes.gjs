import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import ColorPalettes from "discourse/admin/components/admin-config-areas/color-palettes";
import AdminConfigColorPalettesIndexController from "discourse/admin/controllers/admin-config/color-palettes/index";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

// Spike: Branding › Color palettes is today's color palettes list, driven by
// its own instance of today's controller.
export default class AdminFeatureColorPalettes extends Component {
  @tracked loaded = false;

  palettes = AdminConfigColorPalettesIndexController.create(
    getOwner(this).ownerInjection()
  );

  constructor() {
    super(...arguments);
    this.load();
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.palettes.destroy();
  }

  async load() {
    try {
      const data = await ajax("/admin/config/colors");
      if (!this.isDestroying) {
        this.palettes.setPalettes(data);
        this.loaded = true;
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{if this.loaded false true}}>
      <ColorPalettes @controller={{this.palettes}} />
    </DConditionalLoadingSpinner>
  </template>
}
