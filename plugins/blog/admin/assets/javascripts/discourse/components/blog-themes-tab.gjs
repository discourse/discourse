import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminLoadedContent from "discourse/admin/components/admin-loaded-content";
import { ajax } from "discourse/lib/ajax";
import BlogThemesList from "./blog-themes-list.gjs";

// Themes › Blog themes: the list, loaded by the tab instead of its route.
export default class BlogThemesTab extends Component {
  @tracked model;

  @action
  async load() {
    this.model = await ajax("/admin/plugins/blog/themes.json");
  }

  <template>
    <AdminLoadedContent @load={{this.load}} @loaded={{this.model}} as |reload|>
      <BlogThemesList @model={{this.model}} @onChange={{reload}} />
    </AdminLoadedContent>
  </template>
}
