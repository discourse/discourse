# frozen_string_literal: true

DiscourseAutomation::Scriptable.add(DiscourseAutomation::Scripts::SEND_PMS) do
  version 1

  placeholder :sender_username
  placeholder :receiver_username

  field :sender, component: :user
  # Blank only removes a PM target, it does not make the script act as another
  # account, so a deleted account can be dropped from this field.
  field :receiver, component: :user, triggerable: :recurring, removable: true
  field :sendable_pms, component: :pms, accepts_placeholders: true, required: true

  triggerables %i[
                 user_badge_granted
                 user_added_to_group
                 stalled_wiki
                 recurring
                 user_promoted
                 api_call
                 user_removed_from_group
               ]

  script do |context, fields, automation|
    sender_user = utils.resolve_actor(fields["sender"])
    next unless sender_user

    sender_username = sender_user.username
    placeholders = { sender_username: sender_username }.merge(context["placeholders"] || {})

    targets = Array(context["usernames"]).compact

    receiver_field = fields["receiver"] || {}
    receiver_id = Array(receiver_field["user_ids"]).first.to_i
    receiver_user = receiver_id != 0 ? User.find_by(id: receiver_id) : nil
    targets << receiver_user.username if receiver_user

    targets.uniq.each do |username|
      receiver_user_id =
        (
          if receiver_user && DiscourseAutomation.same_username?(receiver_user.username, username)
            receiver_user.id
          else
            nil
          end
        )
      placeholders[:receiver_username] = username
      Array(fields.dig("sendable_pms", "value")).each do |sendable|
        next if !sendable["title"] || !sendable["raw"]

        pm = {}
        pm["title"] = utils.apply_placeholders(sendable["title"], placeholders)
        pm["raw"] = utils.apply_placeholders(sendable["raw"], placeholders)
        if receiver_user_id
          pm["target_user_ids"] = [receiver_user_id]
        else
          pm["target_usernames"] = Array(username)
        end

        utils.send_pm(
          pm,
          sender: sender_user.id,
          automation_id: automation.id,
          delay: sendable["delay"],
        )
      end
    end
  end
end
