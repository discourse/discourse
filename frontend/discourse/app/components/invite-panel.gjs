import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Textarea } from "@ember/component";
import EmberObject, { action, get } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { isEmpty } from "@ember/utils";
import DiscourseLinkedText from "discourse/components/discourse-linked-text";
import GeneratedInviteLink from "discourse/components/generated-invite-link";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import { getNativeContact } from "discourse/lib/pwa-utils";
import { emailValid } from "discourse/lib/utilities";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import DButton from "discourse/ui-kit/d-button";
import DTextField from "discourse/ui-kit/d-text-field";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";

export default class InvitePanel extends Component {
  @service capabilities;
  @service currentUser;
  @service site;
  @service siteSettings;
  @service toasts;

  @tracked ajaxError;
  @tracked customMessage = null;

  /** @type {number[]} */
  @tracked groupIds = [];
  @tracked hasCustomMessage = false;

  // invitee is either a user, group or email
  /** @type {string | null} */
  @tracked invitee = null;
  @tracked invitingExistingUserToTopic = false;
  @tracked isInviteeGroup = false;

  allGroups = this.site.groups.filter((g) => !g.automatic);

  willDestroy() {
    super.willDestroy(...arguments);
    this.args.inviteModel.setProperties({
      error: false,
      saving: false,
      finished: false,
      inviteLink: null,
    });
  }

  get saving() {
    return get(this.args.inviteModel, "saving");
  }

  get allowExistingMembers() {
    return this.invitingToTopic;
  }

  get isStaff() {
    return this.currentUser?.staff;
  }

  get isAdmin() {
    return this.currentUser?.admin;
  }

  get isPM() {
    return this.args.inviteModel?.archetype === "private_message";
  }

  get showApprovalMessage() {
    return this.isStaff && this.siteSettings.must_approve_users;
  }

  get isPrivateTopic() {
    return (
      this.invitingToTopic && this.args.inviteModel?.category?.read_restricted
    );
  }

  get customMessagePlaceholder() {
    return i18n(`invite.custom_message_placeholder`);
  }

  get disabled() {
    if (this.saving) {
      return true;
    }
    if (isEmpty(this.invitee)) {
      return true;
    }

    // when inviting to forum, email must be valid
    if (!this.invitingToTopic && !emailValid(this.invitee)) {
      return true;
    }

    // normal users (not admin) can't invite users to private topic via email
    if (!this.isAdmin && this.isPrivateTopic && emailValid(this.invitee)) {
      return true;
    }

    // when inviting to private topic via email, group name must be specified
    if (
      this.isPrivateTopic &&
      isEmpty(this.groupIds) &&
      emailValid(this.invitee)
    ) {
      return true;
    }

    return false;
  }

  get disabledCopyLink() {
    if (this.hasCustomMessage) {
      return true;
    }
    if (this.saving) {
      return true;
    }
    if (isEmpty(this.invitee)) {
      return true;
    }

    // email must be valid
    if (!emailValid(this.invitee)) {
      return true;
    }

    // normal users (not admin) can't invite users to private topic via email
    if (!this.isAdmin && this.isPrivateTopic && emailValid(this.invitee)) {
      return true;
    }

    // when inviting to private topic via email, group name must be specified
    if (
      this.isPrivateTopic &&
      isEmpty(this.groupIds) &&
      emailValid(this.invitee)
    ) {
      return true;
    }

    return false;
  }

  get buttonTitle() {
    return this.saving ? "topic.inviting" : "topic.invite_reply.action";
  }

  // We are inviting to a topic if the topic isn't the current user.
  // The current user would mean we are inviting to the forum in general.
  get invitingToTopic() {
    return this.args.inviteModel !== this.currentUser;
  }

  get canInviteViaEmail() {
    return this.args.inviteModel === this.currentUser
      ? true
      : this.args.inviteModel?.details?.can_invite_via_email;
  }

  get showCopyInviteButton() {
    return this.canInviteViaEmail && !this.isPM;
  }

  get isGroupOwnerOrAdmin() {
    return (
      this.isAdmin ||
      this.args.inviteModel?.group_users?.some((groupUser) => groupUser.owner)
    );
  }

  // Show Groups? (add invited user to private group)
  get showGroups() {
    return (
      this.isGroupOwnerOrAdmin &&
      this.canInviteViaEmail &&
      !this.isPM &&
      (emailValid(this.invitee) || this.isPrivateTopic || !this.invitingToTopic)
    );
  }

  get showCustomMessage() {
    return (
      this.args.inviteModel === this.currentUser || emailValid(this.invitee)
    );
  }

  get #instructsByEntity() {
    return (
      this.canInviteViaEmail &&
      !this.isPM &&
      this.invitingToTopic &&
      !(this.isPrivateTopic && !this.isAdmin) &&
      !isEmpty(this.invitee)
    );
  }

  get inviteIcon() {
    return this.#instructsByEntity && !emailValid(this.invitee)
      ? "hand-point-right"
      : "envelope";
  }

  // Instructional text for the modal.
  get inviteInstructions() {
    if (!this.canInviteViaEmail) {
      // can't invite via email, only existing users
      return i18n("topic.invite_reply.discourse_connect_enabled");
    } else if (this.isPM) {
      // inviting to a message
      return i18n("topic.invite_private.email_or_username");
    } else if (this.invitingToTopic) {
      // inviting to a private/public topic
      if (this.isPrivateTopic && !this.isAdmin) {
        // inviting to a private topic and is not admin
        return i18n("topic.invite_reply.to_username");
      } else if (isEmpty(this.invitee)) {
        // when inviting to a topic, display instructions based on provided entity
        return i18n("topic.invite_reply.to_topic_blank");
      } else if (emailValid(this.invitee)) {
        return i18n("topic.invite_reply.to_topic_email");
      } else {
        return i18n("topic.invite_reply.to_topic_username");
      }
    } else {
      // inviting to forum
      return i18n("topic.invite_reply.to_forum");
    }
  }

  get showGroupsClass() {
    return this.isPrivateTopic ? "required" : "optional";
  }

  get errorMessage() {
    if (this.ajaxError) {
      return this.ajaxError;
    }
    return this.isPM
      ? i18n("topic.invite_private.error")
      : i18n("topic.invite_reply.error");
  }

  get placeholderKey() {
    return this.canInviteViaEmail
      ? "topic.invite_private.email_or_username_placeholder"
      : "topic.invite_reply.username_placeholder";
  }

  successMessage(invitee) {
    if (this.isInviteeGroup) {
      return i18n("topic.invite_private.success_group");
    } else if (this.isPM) {
      return i18n("topic.invite_private.success");
    } else if (this.invitingExistingUserToTopic) {
      return i18n("topic.invite_reply.success_existing_email", {
        invitee,
      });
    } else if (emailValid(invitee)) {
      return i18n("topic.invite_reply.success_email", { invitee });
    } else {
      return i18n("topic.invite_reply.success_username");
    }
  }

  @action
  createInvite() {
    if (this.disabled) {
      return;
    }

    const model = this.args.inviteModel;
    model.setProperties({ saving: true, error: false });

    if (this.isInviteeGroup) {
      return model
        .createGroupInvite(this.invitee.trim())
        .then(() => {
          model.setProperties({ saving: false, finished: true });
          model.reload().then(() => {
            this.toasts.success({
              data: { message: this.successMessage(this.invitee) },
            });
            this.args.closeModal();
          });
        })
        .catch((e) => this.#onError(e));
    } else {
      return model
        .createInvite(this.invitee.trim(), this.groupIds, this.customMessage)
        .then((result) => {
          model.setProperties({ saving: false, finished: true });
          if (this.isPM) {
            if (result && result.user) {
              model.details.allowed_users.push(EmberObject.create(result.user));
            }
            this.toasts.success({
              data: { message: this.successMessage(this.invitee) },
            });
            this.args.closeModal();
          } else if (
            this.invitingToTopic &&
            emailValid(this.invitee.trim()) &&
            result &&
            result.user
          ) {
            this.invitingExistingUserToTopic = true;

            this.toasts.success({
              data: { message: this.successMessage(this.invitee) },
            });
            this.args.closeModal();
          }
        })
        .catch((e) => this.#onError(e));
    }
  }

  @action
  generateInviteLink() {
    if (this.disabled) {
      return;
    }

    const model = this.args.inviteModel;
    model.setProperties({ saving: true, error: false });

    const topicId = this.invitingToTopic ? model.id : undefined;

    return model
      .generateInviteLink(this.invitee.trim(), this.groupIds, topicId)
      .then((result) => {
        model.setProperties({
          saving: false,
          finished: true,
          inviteLink: result.link,
        });
      })
      .catch((e) => this.#onError(e));
  }

  @action
  showCustomMessageBox() {
    this.hasCustomMessage = !this.hasCustomMessage;
    if (this.hasCustomMessage) {
      if (this.args.inviteModel === this.currentUser) {
        this.customMessage = i18n("invite.custom_message_template_forum");
      } else {
        this.customMessage = i18n("invite.custom_message_template_topic");
      }
    } else {
      this.customMessage = null;
    }
  }

  @action
  searchContact() {
    getNativeContact(this.capabilities, ["email"], false).then((result) => {
      this.invitee = result[0].email[0];
    });
  }

  @action
  setGroupIds(groupIds) {
    this.groupIds = groupIds;
  }

  @action
  updateInvitee(selected, content) {
    let invitee = content.find((c) => c.id === selected[0]);
    if (!invitee && content.length) {
      invitee =
        typeof content[0] === "string" ? { id: content[0] } : content[0];
    }
    if (invitee) {
      this.invitee = invitee.id.trim();
      // TODO (select-kit-replacement-cleanup): Only `type` remains once select-kit is removed.
      this.isInviteeGroup = invitee.isGroup || invitee.type === "group";
    } else {
      this.invitee = null;
      this.isInviteeGroup = false;
    }
  }

  #onError(e) {
    this.ajaxError = e.jqXHR.responseJSON?.errors?.[0] ?? null;
    this.args.inviteModel.setProperties({ saving: false, error: true });
  }

  <template>
    <div ...attributes>
      {{#if @inviteModel.error}}
        <div class="alert alert-error">
          {{trustHTML this.errorMessage}}
        </div>
      {{/if}}

      <div class="body">
        {{#if @inviteModel.finished}}
          {{#if @inviteModel.inviteLink}}
            <GeneratedInviteLink
              @email={{this.invitee}}
              @link={{@inviteModel.inviteLink}}
            />
          {{/if}}
        {{else}}
          <div class="invite-user-control">
            <label class="instructions">{{this.inviteInstructions}}</label>
            <div class="invite-user-input-wrapper">
              {{! TODO (select-kit-replacement-cleanup): Keep the picker switch until rollout completes. }}
              {{#if
                (and
                  this.allowExistingMembers
                  this.siteSettings.enable_new_select_controls
                )
              }}
                <DSelectUser
                  class="invite-user-input"
                  @clearMode="button"
                  @emails={{this.canInviteViaEmail}}
                  @excludeCurrentUser={{true}}
                  @includeGroups={{if this.isPM "messageable"}}
                  @onChange={{legacyPickOne this.updateInvitee}}
                  @texts={{hash
                    placeholder=(i18n this.placeholderKey)
                    searchPlaceholder=(i18n this.placeholderKey)
                  }}
                  @value={{this.invitee}}
                />
              {{else if this.allowExistingMembers}}
                {{! TODO (select-kit-replacement-cleanup): Remove the legacy picker after rollout. }}
                <EmailGroupUserChooser
                  class="invite-user-input"
                  @onChange={{this.updateInvitee}}
                  @options={{hash
                    maximum=1
                    allowEmails=this.canInviteViaEmail
                    excludeCurrentUser=true
                    includeMessageableGroups=this.isPM
                    filterPlaceholder=this.placeholderKey
                    fullWidthWrap=true
                  }}
                  @value={{this.invitee}}
                />
              {{else}}
                <DTextField
                  class="email-or-username-input"
                  @placeholderKey="topic.invite_reply.email_placeholder"
                  @value={{this.invitee}}
                />
              {{/if}}
              {{#if this.capabilities.hasContactPicker}}
                <DButton
                  class="btn-primary open-contact-picker"
                  @action={{this.searchContact}}
                  @icon="address-book"
                />
              {{/if}}
            </div>
          </div>

          {{#if this.showGroups}}
            <div class="group-access-control">
              <label class="instructions {{this.showGroupsClass}}">
                {{i18n "topic.automatically_add_to_groups"}}
              </label>
              {{! TODO (select-kit-replacement-cleanup): Keep the picker switch until rollout completes. }}
              {{#if this.siteSettings.enable_new_select_controls}}
                <DSelectGroup
                  @multiple={{true}}
                  @onChange={{this.setGroupIds}}
                  @options={{this.allGroups}}
                  @value={{this.groupIds}}
                />
              {{else}}
                {{! TODO (select-kit-replacement-cleanup): Remove the legacy picker after rollout. }}
                <GroupChooser
                  @content={{this.allGroups}}
                  @labelProperty="name"
                  @onChange={{fn (mut this.groupIds)}}
                  @value={{this.groupIds}}
                />
              {{/if}}
            </div>
          {{/if}}

          {{#if this.showCustomMessage}}
            <div class="show-custom-message-control">
              <label class="instructions">
                <DiscourseLinkedText
                  class="optional"
                  @action={{this.showCustomMessageBox}}
                  @text="invite.custom_message"
                />
              </label>
              {{#if this.hasCustomMessage}}
                <Textarea
                  placeholder={{this.customMessagePlaceholder}}
                  @value={{this.customMessage}}
                />
              {{/if}}
            </div>
          {{/if}}
        {{/if}}

        {{#if this.showApprovalMessage}}
          <label class="instructions approval-notice">
            {{i18n "invite.approval_not_required"}}
          </label>
        {{/if}}
      </div>

      <div class="footer">
        {{#if @inviteModel.finished}}
          <DButton class="btn-primary" @action={{@closeModal}} @label="close" />
        {{else}}
          <DButton
            class="btn-primary send-invite"
            @action={{this.createInvite}}
            @disabled={{this.disabled}}
            @icon={{this.inviteIcon}}
            @label={{this.buttonTitle}}
          />
          {{#if this.showCopyInviteButton}}
            <DButton
              class="btn-primary generate-invite-link"
              @action={{this.generateInviteLink}}
              @disabled={{this.disabledCopyLink}}
              @icon="link"
              @label="user.invited.generate_link"
            />
          {{/if}}
        {{/if}}
      </div>
    </div>
  </template>
}
