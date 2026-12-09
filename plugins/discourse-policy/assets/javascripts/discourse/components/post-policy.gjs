import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { modifier } from "ember-modifier";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import DButton from "discourse/ui-kit/d-button";
import DUserLink from "discourse/ui-kit/d-user-link";
import dBoundAvatarTemplate from "discourse/ui-kit/helpers/d-bound-avatar-template";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";
import PolicyBuilder from "./modal/policy-builder.gjs";

// Cooked post updates can remount the widget while its post stays in the stream.
const openUserLists = new WeakMap();
const avatarObservers = new WeakMap();

const hideClippedAvatar = modifier((element) => {
  const root = element.parentElement;
  let observation = avatarObservers.get(root);
  if (!observation) {
    const observer = new IntersectionObserver(
      (entries) => {
        for (const { target, intersectionRatio } of entries) {
          target.inert = intersectionRatio < 1;
        }
      },
      { root, threshold: 1 }
    );
    observation = { observer, count: 0 };
    avatarObservers.set(root, observation);
  }

  observation.count++;
  observation.observer.observe(element);
  return () => {
    observation.observer.unobserve(element);
    if (--observation.count === 0) {
      observation.observer.disconnect();
      avatarObservers.delete(root);
    }
  };
});

const PolicyAvatar = <template>
  <DUserLink class="policy-footer__avatar" ...attributes @user={{@user}}>
    {{dBoundAvatarTemplate
      @user.avatar_template
      "small"
      (hash alt=@user.username title=@user.username)
    }}
  </DUserLink>
</template>;

const PolicyLoadMore = <template>
  {{#if (or @count @reserve)}}
    <DButton
      aria-hidden={{unless @count "true"}}
      class={{dConcatClass
        "btn-transparent policy-footer__load-more"
        (if @count "load-more-users" "--placeholder")
      }}
      @action={{@action}}
      @actionParam={{@list}}
      @disabled={{or @disabled (not @count)}}
      @icon="user"
      @translatedAriaLabel={{i18n
        "discourse_policy.show_more_users"
        count=@count
      }}
    >+ {{@count}}</DButton>
  {{/if}}
</template>;

export default class PostPolicy extends Component {
  @service appEvents;
  @service currentUser;
  @service modal;

  @tracked isLoading = false;
  @tracked isLoadingUsers = false;

  #isSaving = false;
  #refreshGeneration = 0;

  constructor() {
    super(...arguments);
    this.appEvents.on("policy:changed", this, "policyChanged");
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.appEvents.off("policy:changed", this, "policyChanged");
  }

  get post() {
    return this.args.post;
  }

  get policy() {
    return this.args.policy;
  }

  get acceptedCount() {
    return this.post.policy_accepted_by_count ?? 0;
  }

  get notAcceptedCount() {
    return this.post.policy_not_accepted_by_count ?? 0;
  }

  get hasActions() {
    return this.post.policy_can_accept || this.post.policy_can_revoke;
  }

  get showsStats() {
    return (
      this.post.policy_stats || this.acceptedCount || this.notAcceptedCount
    );
  }

  get openUserList() {
    return this.#openUserListState.value.list;
  }

  get reservesLoadMore() {
    return this.#openUserListState.value.reserveLoadMore;
  }

  get showsAcceptedUsers() {
    return this.openUserList === "accepted";
  }

  get showsNotAcceptedUsers() {
    return this.openUserList === "not-accepted";
  }

  get acceptButtonClasses() {
    let classes = "accept btn-accept-policy";
    if (!this.post?.policy_accepted || this.post?.policy_revoked) {
      classes += " btn-primary";
    }
    return classes;
  }

  get revokeButtonClasses() {
    let classes = "revoke btn-revoke-policy";
    if (!this.post?.policy_revoked || this.post?.policy_accepted) {
      classes += " btn-danger";
    }
    return classes;
  }

  get remainingAcceptedUsers() {
    return Math.max(0, this.acceptedCount - this.acceptedUsers.length);
  }

  get acceptedUsers() {
    return this.post?.get("policy_accepted_by") || [];
  }

  get remainingNotAcceptedUsers() {
    return Math.max(0, this.notAcceptedCount - this.notAcceptedUsers.length);
  }

  get notAcceptedUsers() {
    return this.post?.get("policy_not_accepted_by") || [];
  }

  get canManagePolicy() {
    return (
      this.currentUser &&
      (this.currentUser.staff ||
        this.currentUser.id === this.post?.get("user_id"))
    );
  }

  get #openUserListState() {
    let state = openUserLists.get(this.post);
    if (!state) {
      state = tracked({ list: null, reserveLoadMore: false });
      openUserLists.set(this.post, state);
    }
    return state;
  }

  @bind
  async policyChanged({ message }) {
    if (message.id !== this.post?.id || this.#isSaving) {
      return;
    }

    try {
      await this.#refreshPolicy(this.post);
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async updatePolicy(policyAction) {
    if (this.isLoading) {
      return;
    }

    const post = this.post;
    this.isLoading = true;
    this.#isSaving = true;
    this.#refreshGeneration++;

    try {
      await ajax(`/policy/${policyAction}`, {
        type: "PUT",
        data: { post_id: post.id },
      });
      this.#isSaving = false;
      await this.#refreshPolicy(post);
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.#isSaving = false;
      this.isLoading = false;
    }
  }

  @action
  async loadMoreUsers(list) {
    if (this.isLoading || this.isLoadingUsers) {
      return;
    }

    const post = this.post;
    const field =
      list === "accepted" ? "policy_accepted_by" : "policy_not_accepted_by";
    const users = post.get(field) || [];
    const generation = this.#refreshGeneration;
    this.#rememberLoadMore();
    this.isLoadingUsers = true;

    try {
      const result = await ajax(`/policy/${list}`, {
        data: { post_id: post.id, offset: users.length },
      });

      if (generation === this.#refreshGeneration && !this.isDestroying) {
        const ids = new Set(users.map((user) => user.id));
        if (result.users.some((user) => ids.has(user.id))) {
          await this.#refreshPolicy(post);
        } else {
          post.set(field, [...users, ...result.users]);
        }
      }
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.isLoadingUsers = false;
    }
  }

  @action
  editPolicy() {
    this.modal.show(PolicyBuilder, {
      model: {
        insertMode: false,
        post: this.post,
        policy: this.policy,
      },
    });
  }

  @action
  toggleShowUsers(list) {
    const state = this.#openUserListState;
    state.value = {
      list: state.value.list === list ? null : list,
      reserveLoadMore: false,
    };
    this.#rememberLoadMore();
  }

  #rememberLoadMore() {
    if (
      (this.showsAcceptedUsers && this.remainingAcceptedUsers) ||
      (this.showsNotAcceptedUsers && this.remainingNotAcceptedUsers)
    ) {
      const state = this.#openUserListState;
      if (!state.value.reserveLoadMore) {
        state.value = { ...state.value, reserveLoadMore: true };
      }
    }
  }

  #keepAvatarSlots(currentUsers, refreshedUsers) {
    const currentIds = new Set(currentUsers.map((user) => user.id));
    const refreshedById = new Map(
      refreshedUsers.map((user) => [user.id, user])
    );
    const replacements = refreshedUsers.filter(
      (user) => !currentIds.has(user.id)
    );
    const slots = currentUsers.map(
      (user) => refreshedById.get(user.id) ?? replacements.shift()
    );

    // When the list shrinks, fill empty slots from the end to keep other avatars in place.
    const extras = slots.splice(refreshedUsers.length).filter(Boolean);
    return slots.map((user) => user ?? extras.pop()).concat(replacements);
  }

  async #extendUserList(post, list, firstPage, visibleCount) {
    const users = [...firstPage];
    const ids = new Set(users.map((user) => user.id));
    let offset = users.length;

    while (users.length < visibleCount) {
      const page = await ajax(`/policy/${list}`, {
        data: { post_id: post.id, offset },
      });
      if (!page.users.length) {
        break;
      }
      offset += page.users.length;
      for (const user of page.users) {
        if (!ids.has(user.id)) {
          users.push(user);
          ids.add(user.id);
        }
      }
    }

    return users.slice(0, visibleCount);
  }

  async #refreshPolicy(post) {
    const generation = ++this.#refreshGeneration;
    const result = await ajax(`/posts/${post.id}.json`);
    let accepted = result.policy_accepted_by || [];
    let notAccepted = result.policy_not_accepted_by || [];

    // A post refresh only returns the first page, even when the open list has loaded more.
    const openList = openUserLists.get(post)?.value.list;
    if (openList === "accepted" && accepted.length) {
      const visibleCount = Math.min(
        post.policy_accepted_by?.length ?? 0,
        result.policy_accepted_by_count
      );
      if (visibleCount > accepted.length) {
        accepted = await this.#extendUserList(
          post,
          openList,
          accepted,
          visibleCount
        );
      }
    } else if (openList === "not-accepted" && notAccepted.length) {
      const visibleCount = Math.min(
        post.policy_not_accepted_by?.length ?? 0,
        result.policy_not_accepted_by_count
      );
      if (visibleCount > notAccepted.length) {
        notAccepted = await this.#extendUserList(
          post,
          openList,
          notAccepted,
          visibleCount
        );
      }
    }

    if (generation !== this.#refreshGeneration || this.isDestroying) {
      return;
    }

    if (post === this.post) {
      this.#rememberLoadMore();
    }
    post.setProperties({
      policy_can_accept: result.policy_can_accept,
      policy_can_revoke: result.policy_can_revoke,
      policy_accepted: result.policy_accepted,
      policy_revoked: result.policy_revoked,
      policy_stats: result.policy_stats,
      policy_not_accepted_by: this.#keepAvatarSlots(
        post.policy_not_accepted_by || [],
        notAccepted
      ),
      policy_not_accepted_by_count: result.policy_not_accepted_by_count,
      policy_accepted_by: this.#keepAvatarSlots(
        post.policy_accepted_by || [],
        accepted
      ),
      policy_accepted_by_count: result.policy_accepted_by_count,
    });
  }

  <template>
    {{#if
      (and this.post (or this.hasActions this.showsStats this.canManagePolicy))
    }}
      <div class="policy-footer">
        {{#if (or this.hasActions this.canManagePolicy)}}
          <div class="policy-footer__controls">
            {{#if this.hasActions}}
              <div class="policy-actions">
                {{#if this.post.policy_can_accept}}
                  <DButton
                    class={{this.acceptButtonClasses}}
                    @action={{this.updatePolicy}}
                    @actionParam="accept"
                    @icon={{if
                      this.post.policy_accepted
                      "check"
                      "file-signature"
                    }}
                    @isLoading={{this.isLoading}}
                    @translatedLabel={{this.policy.accept}}
                  />
                {{/if}}

                {{#if this.post.policy_can_revoke}}
                  <DButton
                    class={{this.revokeButtonClasses}}
                    @action={{this.updatePolicy}}
                    @actionParam="unaccept"
                    @icon={{if
                      this.post.policy_revoked
                      "check"
                      "arrow-rotate-left"
                    }}
                    @isLoading={{this.isLoading}}
                    @translatedLabel={{this.policy.revoke}}
                  />
                {{/if}}
              </div>
            {{/if}}

            {{#if this.canManagePolicy}}
              <DButton
                class="btn-default edit-policy-settings-btn"
                @action={{this.editPolicy}}
                @icon="gear"
                @title="discourse_policy.builder.edit"
              />
            {{/if}}
          </div>
        {{/if}}

        {{#if this.showsStats}}
          <div class="user-lists">
            {{#if (or this.acceptedCount this.notAcceptedCount)}}
              <div
                class={{dConcatClass
                  "policy-footer__counts"
                  (if this.openUserList "--expanded")
                }}
              >
                <DButton
                  class="btn-transparent toggle toggle-not-accepted"
                  @action={{this.toggleShowUsers}}
                  @actionParam="not-accepted"
                  @ariaExpanded={{this.showsNotAcceptedUsers}}
                  @icon="user-xmark"
                  @label={{if
                    this.openUserList
                    "discourse_policy.not_accepted"
                  }}
                  @title="discourse_policy.not_accepted_tooltip"
                  @translatedAriaLabel={{i18n
                    "discourse_policy.not_accepted_count"
                    count=this.notAcceptedCount
                  }}
                >
                  <span class="user-count">{{this.notAcceptedCount}}</span>
                </DButton>
                {{#unless this.openUserList}}
                  <span
                    aria-hidden="true"
                    class="policy-footer__count-divider"
                  ></span>
                {{/unless}}
                <DButton
                  class="btn-transparent toggle toggle-accepted"
                  @action={{this.toggleShowUsers}}
                  @actionParam="accepted"
                  @ariaExpanded={{this.showsAcceptedUsers}}
                  @icon="user-check"
                  @label={{if this.openUserList "discourse_policy.accepted"}}
                  @title="discourse_policy.accepted_tooltip"
                  @translatedAriaLabel={{i18n
                    "discourse_policy.accepted_count"
                    count=this.acceptedCount
                  }}
                >
                  <span class="user-count">{{this.acceptedCount}}</span>
                </DButton>
                {{#if (and (not this.openUserList) this.acceptedUsers.length)}}
                  <div class="policy-footer__avatar-preview">
                    {{#each this.acceptedUsers key="id" as |user|}}
                      <PolicyAvatar @user={{user}} {{hideClippedAvatar}} />
                    {{/each}}
                  </div>
                {{/if}}
              </div>

              {{#if this.showsAcceptedUsers}}
                <div class="users accepted">
                  {{#each this.acceptedUsers key="id" as |user|}}
                    <PolicyAvatar @user={{user}} />
                  {{/each}}
                  {{#if this.acceptedCount}}
                    <PolicyLoadMore
                      @action={{this.loadMoreUsers}}
                      @count={{this.remainingAcceptedUsers}}
                      @disabled={{or this.isLoading this.isLoadingUsers}}
                      @list="accepted"
                      @reserve={{this.reservesLoadMore}}
                    />
                  {{else}}
                    <span>{{i18n "discourse_policy.no_accepted_users"}}</span>
                  {{/if}}
                </div>
              {{else if this.showsNotAcceptedUsers}}
                <div class="users not-accepted">
                  {{#each this.notAcceptedUsers key="id" as |user|}}
                    <PolicyAvatar @user={{user}} />
                  {{/each}}
                  {{#if this.notAcceptedCount}}
                    <PolicyLoadMore
                      @action={{this.loadMoreUsers}}
                      @count={{this.remainingNotAcceptedUsers}}
                      @disabled={{or this.isLoading this.isLoadingUsers}}
                      @list="not-accepted"
                      @reserve={{this.reservesLoadMore}}
                    />
                  {{else}}
                    <span>{{i18n
                        "discourse_policy.no_not_accepted_users"
                      }}</span>
                  {{/if}}
                </div>
              {{/if}}
            {{else}}
              <span class="no-possible-users">
                {{i18n "discourse_policy.no_possible_users"}}
              </span>
            {{/if}}
          </div>
        {{/if}}
      </div>
    {{/if}}
  </template>
}
