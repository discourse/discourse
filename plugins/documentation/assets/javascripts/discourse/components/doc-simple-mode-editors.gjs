import Component from "@glimmer/component";
import DMenu from "discourse/float-kit/components/d-menu";
import userPrioritizedName from "discourse/helpers/user-prioritized-name";
import { formatUsername } from "discourse/lib/utilities";
import DInterpolatedTranslation from "discourse/ui-kit/d-interpolated-translation";
import DUserAvatar from "discourse/ui-kit/d-user-avatar";
import DUserLink from "discourse/ui-kit/d-user-link";
import { i18n } from "discourse-i18n";
import { inDocSimpleMode } from "../lib/simple-mode.js";

const MAX_VISIBLE_AVATARS = 4;

export default class DocSimpleModeEditors extends Component {
  static shouldRender(args, _context, owner) {
    const siteSettings = owner.lookup("service:site-settings");
    return (
      args.post?.post_number === 1 &&
      inDocSimpleMode(siteSettings, args.post?.topic?.category)
    );
  }

  get editors() {
    const serialized = this.args.outletArgs.post?.doc_editors?.users;
    if (serialized?.length) {
      return serialized;
    }

    const fallback =
      this.args.outletArgs.user || this.args.outletArgs.post?.user;
    return fallback ? [fallback] : [];
  }

  get totalCount() {
    return (
      this.args.outletArgs.post?.doc_editors?.total_count ?? this.editors.length
    );
  }

  get isMultiEditor() {
    return this.totalCount > 1;
  }

  get singleEditor() {
    return this.editors[0] ?? null;
  }

  get singleEditorName() {
    return this.singleEditor ? userPrioritizedName(this.singleEditor) : null;
  }

  get visibleEditors() {
    return this.editors.slice(0, MAX_VISIBLE_AVATARS);
  }

  get overflowCount() {
    return Math.max(0, this.totalCount - this.visibleEditors.length);
  }

  get unlistedCount() {
    return Math.max(0, this.totalCount - this.editors.length);
  }

  get translationKey() {
    if (this.isMultiEditor || (this.args.outletArgs.post?.version || 1) > 1) {
      return "documentation.simple_mode.edited_by";
    }
    return "documentation.simple_mode.created_by";
  }

  showSecondaryUsername(user) {
    const prioritized = userPrioritizedName(user);
    return user.username && prioritized !== formatUsername(user.username);
  }

  <template>
    {{#if this.editors.length}}
      <div class="doc-simple-mode-editors">
        <DInterpolatedTranslation @key={{this.translationKey}} as |Placeholder|>
          <Placeholder @class="doc-simple-mode-editors__users" @name="editor">
            {{#if this.isMultiEditor}}
              <span class="doc-simple-mode-editors__avatar-stack">
                {{#each this.visibleEditors key="id" as |editor|}}
                  <DUserAvatar
                    class="doc-simple-mode-editors__avatar"
                    @ariaHidden={{false}}
                    @ariaLabel={{i18n
                      "user.profile_possessive"
                      username=(userPrioritizedName editor)
                    }}
                    @size="tiny"
                    @user={{editor}}
                  />
                {{/each}}
                {{#if this.overflowCount}}
                  <DMenu
                    @ariaLabel={{i18n
                      "documentation.simple_mode.more_editors_aria"
                      count=this.overflowCount
                    }}
                    @identifier="doc-simple-mode-editors"
                    @modalForMobile={{true}}
                    @triggerClass="btn-flat doc-simple-mode-editors__more"
                  >
                    <:trigger>+{{this.overflowCount}}</:trigger>
                    <:content>
                      <div
                        class="doc-simple-mode-editors-menu trigger-user-card"
                      >
                        <ul class="doc-simple-mode-editors-menu__list">
                          {{#each this.editors key="id" as |editor|}}
                            <li class="doc-simple-mode-editors-menu__item">
                              <DUserAvatar @size="small" @user={{editor}} />
                              <div
                                class="doc-simple-mode-editors-menu__user-info"
                              >
                                <DUserLink
                                  class="doc-simple-mode-editors-menu__name"
                                  @user={{editor}}
                                >
                                  {{userPrioritizedName editor}}
                                </DUserLink>
                                {{#if (this.showSecondaryUsername editor)}}
                                  <DUserLink
                                    class="doc-simple-mode-editors-menu__username"
                                    @ariaHidden={{true}}
                                    @user={{editor}}
                                  >
                                    @{{formatUsername editor.username}}
                                  </DUserLink>
                                {{/if}}
                              </div>
                            </li>
                          {{/each}}
                        </ul>
                        {{#if this.unlistedCount}}
                          <div class="doc-simple-mode-editors-menu__overflow">
                            {{i18n
                              "documentation.simple_mode.more_editors"
                              count=this.unlistedCount
                            }}
                          </div>
                        {{/if}}
                      </div>
                    </:content>
                  </DMenu>
                {{/if}}
              </span>
            {{else if this.singleEditor}}
              <DUserAvatar
                class="doc-simple-mode-editors__avatar"
                @hideTitle={{true}}
                @size="tiny"
                @user={{this.singleEditor}}
              />
              <DUserLink
                class="doc-simple-mode-editors__name"
                @ariaLabel={{i18n
                  "user.profile_possessive"
                  username=this.singleEditorName
                }}
                @user={{this.singleEditor}}
              >
                {{this.singleEditorName}}
              </DUserLink>
            {{/if}}
          </Placeholder>
        </DInterpolatedTranslation>
      </div>
    {{/if}}
  </template>
}
