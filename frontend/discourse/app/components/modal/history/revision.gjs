import Component from "@glimmer/component";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import DSegmentedControl from "discourse/components/d-segmented-control";
import PluginOutlet from "discourse/components/plugin-outlet";
import DMenu from "discourse/float-kit/components/d-menu";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import lazyHash from "discourse/helpers/lazy-hash";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dAgeWithTooltip from "discourse/ui-kit/helpers/d-age-with-tooltip";
import dBoundAvatarTemplate from "discourse/ui-kit/helpers/d-bound-avatar-template";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

export default class Revision extends Component {
  @service capabilities;
  @service site;
  @service siteSettings;

  get contentOptions() {
    return ["rendered", "raw"].map((value) => ({
      value,
      label: i18n(`post.revisions.displays.${value}`),
      class: `revision-display__${value}`,
    }));
  }

  get layoutOptions() {
    return ["unified", "split"].map((value) => ({
      value,
      label: i18n(`post.revisions.displays.${value}`),
      class: `revision-display__${value}`,
      icon: value === "unified" ? "far-square" : "table-columns",
    }));
  }

  get layoutLabel() {
    return i18n(
      `post.revisions.displays.${this.args.isUnified ? "unified" : "split"}`
    );
  }

  get layoutTitle() {
    return i18n("post.revisions.displays.current_layout", {
      layout: this.layoutLabel,
    });
  }

  @action
  selectContent(value) {
    this.args.setContent(value === "raw");
  }

  @action
  selectLayout(value) {
    this.args.setLayout(value === "unified");
  }

  @action
  async selectMenuLayout(close, value) {
    await close();
    this.selectLayout(value);
  }

  <template>
    <div id="revision">
      <div id="revision-details">
        {{dIcon "pencil"}}
        <LinkTo
          class="revision-details__user"
          @model={{@model.username}}
          @route="user"
        >
          {{dBoundAvatarTemplate @model.avatar_template "small"}}
          {{#if this.siteSettings.prioritize_full_name_in_ux}}
            {{@model.acting_user_name}}
          {{else}}
            {{@model.username}}
          {{/if}}
        </LinkTo>
        <PluginOutlet
          @name="revision-user-details-after"
          @outletArgs={{lazyHash model=@model}}
        />

        <span class="date">
          {{dAgeWithTooltip @model.created_at format="medium"}}
        </span>

        {{#if @model.edit_reason}}
          <span class="edit-reason">{{@model.edit_reason}}</span>
        {{/if}}

        {{#if @model.unlisted}}
          <DTooltip
            class="revision-details__unlisted"
            @content={{i18n "post.revisions.unlisted.description"}}
          >
            <:trigger>
              {{dIcon "list"}}
              <span>{{i18n "post.revisions.unlisted.label"}}</span>
            </:trigger>
          </DTooltip>
        {{/if}}

        {{#if this.site.desktopView}}
          <span>
            {{#if @model.user_changes}}
              {{dBoundAvatarTemplate
                @model.user_changes.previous.avatar_template
                "small"
              }}
              {{@model.user_changes.previous.username}}
              &rarr;
              {{dBoundAvatarTemplate
                @model.user_changes.current.avatar_template
                "small"
              }}
              {{@model.user_changes.current.username}}
            {{/if}}

            {{#if @model.reply_to_post_number_changes}}
              <span class="reply-to-changes">
                {{dIcon "reply"}}
                {{#if @model.reply_to_post_number_changes.previous}}
                  <span
                  >#{{@model.reply_to_post_number_changes.previous.post_number}}</span>
                  {{#if
                    @model.reply_to_post_number_changes.previous.avatar_template
                  }}
                    {{dBoundAvatarTemplate
                      @model.reply_to_post_number_changes.previous.avatar_template
                      "small"
                    }}
                    {{@model.reply_to_post_number_changes.previous.username}}
                  {{/if}}
                {{else}}
                  <span class="diff-del">{{i18n
                      "post.revisions.reply_to.none"
                    }}</span>
                {{/if}}
                &rarr;
                {{#if @model.reply_to_post_number_changes.current}}
                  <span
                  >#{{@model.reply_to_post_number_changes.current.post_number}}</span>
                  {{#if
                    @model.reply_to_post_number_changes.current.avatar_template
                  }}
                    {{dBoundAvatarTemplate
                      @model.reply_to_post_number_changes.current.avatar_template
                      "small"
                    }}
                    {{@model.reply_to_post_number_changes.current.username}}
                  {{/if}}
                {{else}}
                  <span class="diff-ins">{{i18n
                      "post.revisions.reply_to.none"
                    }}</span>
                {{/if}}
              </span>
            {{/if}}

            {{#if @model.wiki_changes}}
              {{dIcon
                "far-pen-to-square"
                class=(if @model.wiki_changes.current "diff-ins" "diff-del")
              }}
            {{/if}}

            {{#if @model.post_type_changes}}
              {{dIcon
                "shield-halved"
                class=(if
                  (eq
                    @model.post_type_changes.current
                    this.site.post_types.moderator_action
                  )
                  "diff-del"
                  "diff-ins"
                )
              }}
            {{/if}}

            {{#if @model.archetype_changes}}
              {{dIcon
                (if
                  (eq @model.archetype_changes.current "private_message")
                  "envelope"
                  "comment"
                )
              }}
            {{/if}}

            {{#if
              (and @model.category_id_changes (not @model.archetype_changes))
            }}
              {{#if @previousCategory}}
                {{trustHTML @previousCategory}}
              {{else}}
                {{dIcon "far-eye-slash" class="diff-del"}}
              {{/if}}
              &rarr;
              {{#if @currentCategory}}
                {{trustHTML @currentCategory}}
              {{else}}
                {{dIcon "far-eye-slash" class="diff-ins"}}
              {{/if}}
            {{/if}}
          </span>
        {{/if}}
      </div>

      <div class="revision-display" id="display-modes">
        <DSegmentedControl
          @items={{this.contentOptions}}
          @label="post.revisions.displays.content"
          @name="revision-content"
          @onSelect={{this.selectContent}}
          @value={{if @isRaw "raw" "rendered"}}
        />
        {{#if this.capabilities.viewport.sm}}
          <DSegmentedControl
            @items={{this.layoutOptions}}
            @label="post.revisions.displays.layout"
            @name="revision-layout"
            @onSelect={{this.selectLayout}}
            @value={{if @isUnified "unified" "split"}}
          />
        {{else}}
          <DMenu
            @identifier="revision-layout"
            @inline={{true}}
            @title={{this.layoutTitle}}
            @triggerClass="btn-default revision-display__layout-trigger"
          >
            <:trigger>{{this.layoutLabel}} {{dIcon "angle-down"}}</:trigger>
            <:content as |menu|>
              <DDropdownMenu as |dropdown|>
                {{#each this.layoutOptions as |option|}}
                  <dropdown.item>
                    <DButton
                      class={{option.class}}
                      @action={{fn
                        this.selectMenuLayout
                        menu.close
                        option.value
                      }}
                      @ariaPressed={{eq
                        option.value
                        (if @isUnified "unified" "split")
                      }}
                      @icon={{option.icon}}
                      @translatedLabel={{option.label}}
                    />
                  </dropdown.item>
                {{/each}}
              </DDropdownMenu>
            </:content>
          </DMenu>
        {{/if}}
      </div>
    </div>
  </template>
}
