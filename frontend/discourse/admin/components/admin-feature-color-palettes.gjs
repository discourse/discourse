import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import ColorPalettes from "discourse/admin/components/admin-config-areas/color-palettes";
import ColorPalettesList from "discourse/admin/lib/color-palettes-list";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";

/**
 * Today's color palettes list (/admin/config/colors) in the Color palettes
 * tab of Appearance › Branding.
 */
export default class AdminFeatureColorPalettes extends Component {
  @tracked loaded = false;

  palettes = new ColorPalettesList(getOwner(this));

  constructor() {
    super(...arguments);
    this.load();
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
    <DConditionalLoadingSpinner @condition={{not this.loaded}}>
      <div class="admin-config color-palettes">
        <ColorPalettes @palettes={{this.palettes}} />
      </div>
    </DConditionalLoadingSpinner>
  </template>
}
