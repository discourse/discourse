import Component from "@glimmer/component";
import { service } from "@ember/service";
import { isActiveLink } from "discourse/lib/sidebar/active-link";
import { i18n } from "discourse-i18n";
import SectionLink from "../section-link.gjs";

export default class SidebarCommonAllTagsSectionLink extends Component {
  @service router;

  get scrollIntoView() {
    return (
      this.args.scrollActiveLinkIntoView &&
      isActiveLink({ route: "tags.index" }, this.router)
    );
  }

  <template>
    <SectionLink
      @content={{i18n "sidebar.all_tags"}}
      @linkName="all-tags"
      @prefixType="icon"
      @prefixValue="list"
      @role="treeitem"
      @route="tags.index"
      @scrollIntoView={{this.scrollIntoView}}
    />
  </template>
}
