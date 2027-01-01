import Component from "@glimmer/component";
import EmberObject, { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import EmojiUploader from "discourse/admin/components/emoji-uploader";
import {
  adminPageRoute,
  transitionToAdminPage,
} from "discourse/admin/lib/admin-detail-routes";
import BackButton from "discourse/components/back-button";

export default class AdminConfigAreasEmojisNew extends Component {
  @service router;
  @service currentUser;
  @service adminEmojis;
  @service siteSettings;

  get listRoute() {
    return adminPageRoute("adminEmojis.index", [], this.siteSettings);
  }

  get emojiGroups() {
    return this.adminEmojis.emojiGroups;
  }

  @action
  emojiUploaded(emoji, group) {
    emoji.url += "?t=" + new Date().getTime();
    emoji.group = group;
    emoji.created_by = this.currentUser.username;
    this.adminEmojis.emojis = [
      ...this.adminEmojis.emojis,
      EmberObject.create(emoji),
    ];
    transitionToAdminPage(this.router, this.siteSettings, "adminEmojis.index");
  }

  <template>
    <BackButton
      @label="admin.emoji.back"
      @models={{this.listRoute.models}}
      @route={{this.listRoute.route}}
    />
    <div class="admin-config-area">
      <div class="admin-config-area__primary-content admin-emoji-form">
        <AdminConfigAreaCard @heading="admin.emoji.add">
          <:content>
            <EmojiUploader
              @done={{this.emojiUploaded}}
              @emojiGroups={{this.emojiGroups}}
            />
          </:content>
        </AdminConfigAreaCard>
      </div>
    </div>
  </template>
}
