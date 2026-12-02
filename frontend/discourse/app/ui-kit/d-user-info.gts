import Component from "@glimmer/component";
import type Owner from "@ember/owner";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import formatUsername from "discourse/helpers/format-username";
import lazyHash from "discourse/helpers/lazy-hash";
import { prioritizeNameInUx } from "discourse/lib/settings";
import { userPath } from "discourse/lib/url";
import DUserAvatarFlair, {
  type DUserAvatarFlairUser,
} from "discourse/ui-kit/d-user-avatar-flair";
import DUserStatusMessage, {
  type DUserStatus,
} from "discourse/ui-kit/d-user-status-message";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

/** The site settings this component reads. */
type SiteSettings = {
  enable_names: boolean;
};

/** A user the component shows, such as a `User` model. */
export interface DUserInfoUser extends DUserAvatarFlairUser {
  /** The username, which the links point to. */
  username: string;

  /** The full name, shown when names are enabled. */
  name?: string | null;

  /** The user's title. */
  title?: string | null;

  /** The status shown with `@showStatus`. */
  status?: DUserStatus | null;

  /** Tracks the status while the component is rendered. */
  statusManager?: {
    trackStatus(): void;
    stopTrackingStatus(): void;
  } | null;
}

interface DUserInfoSignature {
  Args: {
    /** The user to show. */
    user?: DUserInfoUser | null;

    /** The size of the component, added as a class. Defaults to `"small"`. */
    size?: string;

    /** Whether the username and name link to the profile. Defaults to `true`. */
    includeLink?: boolean;

    /** Whether to show the avatar. Defaults to `true`. */
    includeAvatar?: boolean;

    /** Whether to show the user's status next to the username. */
    showStatus?: boolean;

    /** Whether the status shows its description. */
    showStatusDescription?: boolean;

    /** The heading level of the username link, for document outlines. */
    headingLevel?: number | string;
  };

  Element: HTMLDivElement;

  Blocks: {
    /** Extra details shown under the user's title. */
    default: [];
  };
}

/** A user's avatar, username, name and title, with links to their profile. */
export default class DUserInfo extends Component<DUserInfoSignature> {
  @service declare siteSettings: SiteSettings;

  constructor(owner: Owner, args: DUserInfoSignature["Args"]) {
    super(owner, args);
    this.args.user?.statusManager?.trackStatus();
  }

  willDestroy() {
    super.willDestroy();
    this.args.user?.statusManager?.stopTrackingStatus();
  }

  get size() {
    return this.args.size ?? "small";
  }

  get includeLink() {
    return this.args.includeLink ?? true;
  }

  get includeAvatar() {
    return this.args.includeAvatar ?? true;
  }

  get dataUsername() {
    return this.args.user?.username;
  }

  get userPath() {
    return userPath(this.args.user?.username);
  }

  get showName() {
    return (
      this.siteSettings.enable_names &&
      (this.args.user?.name?.trim().length ?? 0) > 0
    );
  }

  get nameFirst() {
    return this.showName && prioritizeNameInUx(this.args.user?.name);
  }

  <template>
    <div
      class={{dConcatClass "user-info" this.size}}
      data-username={{this.dataUsername}}
      ...attributes
    >
      {{#if this.includeAvatar}}
        <div class="user-image">
          <div class="user-image-inner">
            <a
              aria-hidden="true"
              data-user-card={{@user.username}}
              href={{this.userPath}}
            >{{dAvatar @user imageSize="large"}}</a>
            <DUserAvatarFlair @user={{@user}} />
          </div>
        </div>
      {{/if}}
      <div class="user-detail">
        <div
          class={{dConcatClass
            "name-line"
            (if @showStatus "--show-status")
            (if this.nameFirst "--name-first")
          }}
        >
          <span class="username-wrapper">
            {{#if this.includeLink}}
              <a
                aria-level={{@headingLevel}}
                data-user-card={{@user.username}}
                href={{this.userPath}}
                role={{if @headingLevel "heading"}}
              >
                <span class="username">{{formatUsername @user.username}}</span>
              </a>
            {{else}}
              <span class="username">{{formatUsername @user.username}}</span>
            {{/if}}
            {{#if (and @showStatus @user.status)}}
              <DUserStatusMessage
                @showDescription={{@showStatusDescription}}
                @status={{@user.status}}
              />
            {{/if}}
          </span>
          {{#if this.showName}}
            <span class="name-wrapper">
              {{#if this.includeLink}}
                <a data-user-card={{@user.username}} href={{this.userPath}}>
                  <span class="name">{{@user.name}}</span>
                </a>
              {{else}}
                <span class="name">{{@user.name}}</span>
              {{/if}}
            </span>
          {{/if}}
          <PluginOutlet
            @connectorTagName="span"
            @name="after-user-name"
            @outletArgs={{lazyHash user=@user}}
          />
        </div>
        <div class="title">{{@user.title}}</div>
        {{#if (has-block)}}
          <div class="details">
            {{yield}}
          </div>
        {{/if}}
      </div>

      <PluginOutlet
        @connectorTagName="div"
        @name="after-user-info"
        @outletArgs={{lazyHash user=@user}}
      />
    </div>
  </template>
}
