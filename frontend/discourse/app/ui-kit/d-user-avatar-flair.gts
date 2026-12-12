import Component from "@glimmer/component";
import { service } from "@ember/service";
import autoGroupFlairForUser from "discourse/lib/avatar-flair";
import { AUTO_GROUPS } from "discourse/lib/constants";
import type Site from "discourse/models/site";
import DAvatarFlair from "discourse/ui-kit/d-avatar-flair";
import { i18n } from "discourse-i18n";

/** The flair attributes of a user, such as a `User` model. */
export interface DUserAvatarFlairUser {
  /** The id of the group whose flair the user shows. */
  flair_group_id?: number | null;

  /** The name of the flair group. */
  flair_name?: string | null;

  /** The icon ID or image URL of the flair. */
  flair_url?: string | null;

  /** The background color of the flair. */
  flair_bg_color?: string | null;

  /** The icon color of the flair. */
  flair_color?: string | null;
}

interface DUserAvatarFlairSignature {
  Args: {
    /** The user whose flair is shown. */
    user?: DUserAvatarFlairUser | null;
  };
}

export default class DUserAvatarFlair extends Component<DUserAvatarFlairSignature> {
  @service declare site: Site;

  get flair() {
    const user = this.args.user;

    if (!user || !user.flair_group_id) {
      return;
    }

    if (user.flair_url || user.flair_bg_color) {
      return {
        flairName: user.flair_name,
        flairUrl: user.flair_url,
        flairBgColor: user.flair_bg_color,
        flairColor: user.flair_color,
      };
    }

    const autoFlairAttrs = autoGroupFlairForUser(this.site, user);
    if (autoFlairAttrs) {
      return {
        flairName: autoFlairAttrs.flair_name,
        flairUrl: autoFlairAttrs.flair_url,
        flairBgColor: autoFlairAttrs.flair_bg_color,
        flairColor: autoFlairAttrs.flair_color,
      };
    }
  }

  get isBotsFlair() {
    return this.args.user?.flair_group_id === AUTO_GROUPS.bots.id;
  }

  get botLabel() {
    return this.isBotsFlair ? i18n("user.bot_account") : undefined;
  }

  <template>
    {{#if this.flair}}
      <DAvatarFlair
        aria-label={{this.botLabel}}
        class={{if this.isBotsFlair "--bot"}}
        role={{if this.isBotsFlair "img"}}
        @flairBgColor={{this.flair.flairBgColor}}
        @flairColor={{this.flair.flairColor}}
        @flairName={{this.flair.flairName}}
        @flairUrl={{this.flair.flairUrl}}
      />
    {{/if}}
  </template>
}
