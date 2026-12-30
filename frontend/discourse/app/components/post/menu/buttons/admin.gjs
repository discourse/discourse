import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import AdminPostMenu from "discourse/components/admin-post-menu";
import DMenu from "discourse/float-kit/components/d-menu";
import { i18n } from "discourse-i18n";

export default class PostMenuAdminButton extends Component {
  static shouldRender(args, context) {
    return (
      args.post.canManage ||
      args.post.can_wiki ||
      args.post.canEditStaffNotes ||
      context.currentUser?.canChangePostOwner
    );
  }

  @cached
  get menuData() {
    return { ...this.args.buttonActions, post: this.args.post };
  }

  <template>
    <DMenu
      class="post-action-menu__admin show-post-admin-menu"
      ...attributes
      @ariaLabel={{i18n "post.controls.admin"}}
      @autofocus={{true}}
      @icon="wrench"
      @identifier="admin-post-menu"
      @label={{if @showLabel (i18n "post.controls.admin_action")}}
      @modalForMobile={{true}}
      @title={{i18n "post.controls.admin"}}
    >
      <:content as |menu|>
        <AdminPostMenu @close={{menu.close}} @data={{this.menuData}} />
      </:content>
    </DMenu>
  </template>
}
