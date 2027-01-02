import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import ColorPalettes from "discourse/admin/components/admin-config-areas/color-palettes";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import ColorPalettesList from "discourse/admin/lib/color-palettes-list";
import { ajax } from "discourse/lib/ajax";

// Spike: the Color palettes feature is today's color palettes list.
export default class AdminFeatureColorPalettes extends Component {
  @tracked loaded = false;

  palettes = new ColorPalettesList(getOwner(this));

  @action
  async load() {
    const data = await ajax("/admin/config/colors");
    if (!this.isDestroying) {
      this.palettes.setPalettes(data);
      this.loaded = true;
    }
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.loaded}}>
      <ColorPalettes @palettes={{this.palettes}} />
    </AdminLoadedContent>
  </template>
}
