import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import BlogThemesList from "./blog-themes-list.gjs";

// Themes › Blog themes: the list, loaded by the tab instead of its route.
export default class BlogThemesTab extends Component {
  @tracked model;

  constructor() {
    super(...arguments);
    this.load();
  }

  @action
  async load() {
    try {
      this.model = await ajax("/admin/plugins/blog/themes.json");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DConditionalLoadingSpinner @condition={{not this.model}}>
      <BlogThemesList @model={{this.model}} @onChange={{this.load}} />
    </DConditionalLoadingSpinner>
  </template>
}
