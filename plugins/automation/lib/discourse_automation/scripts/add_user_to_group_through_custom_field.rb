# frozen_string_literal: true

# This script takes the name of a User Custom Field containing a group name.
# On each run, it ensures that each user belongs to the group name given by that UCF (NOTE: group full_name, not name).
#
# In other words, it designates a certain User Custom Field to act as
# a "pointer" to a group that the user should belong to, and adds users as needed.

DiscourseAutomation::Scriptable.add(
  DiscourseAutomation::Scripts::ADD_USER_TO_GROUP_THROUGH_CUSTOM_FIELD,
) do
  field :custom_field_name, component: :custom_field, required: true

  version 1

  triggerables %i[recurring user_first_logged_in]

  script do |trigger, fields|
    field_id = Integer(fields.dig("custom_field_name", "value").to_s, 10, exception: false)
    user_field = ::UserField.includes(:user_field_options).find_by(id: field_id) if field_id
    next if user_field.nil?

    custom_field_name = "#{::User::USER_FIELD_PREFIX}#{user_field.id}"

    case trigger["kind"]
    when DiscourseAutomation::Triggers::API_CALL, DiscourseAutomation::Triggers::RECURRING
      # mapping of group full_names to ids for quick lookup
      group_ids_by_name =
        Group
          .where(automatic: false)
          .where.not(full_name: [nil, ""])
          .pluck(:full_name, :id)
          .select { |full_name, _| user_field.accepts_value?(full_name) }
          .group_by(&:first)
          .each_with_object({}) do |(full_name, matches), hash|
            hash[full_name] = matches.first.last if matches.one?
          end
      next if group_ids_by_name.empty?

      groups_by_id = {}

      # find users with the custom field who aren't in their designated group
      UserCustomField
        .joins(:user)
        .includes(:user)
        .where(name: custom_field_name, users: { active: true })
        .where("user_custom_fields.value IS NOT NULL AND user_custom_fields.value != ''")
        .where(
          "NOT EXISTS ( SELECT 1 FROM group_users gu JOIN groups g ON g.id = gu.group_id WHERE gu.user_id = user_custom_fields.user_id AND g.full_name = user_custom_fields.value)",
        )
        .find_each do |custom_field|
          next unless group_id = group_ids_by_name[custom_field.value]

          group = groups_by_id[group_id] ||= Group.find(group_id)
          group.add(custom_field.user)
          GroupActionLogger.new(Discourse.system_user, group).log_add_user_to_group(
            custom_field.user,
          )
        end
    when DiscourseAutomation::Triggers::USER_FIRST_LOGGED_IN
      group_names =
        UserCustomField
          .where(user_id: trigger["user"].id, name: custom_field_name)
          .pluck(:value)
          .select { |value| value.present? && user_field.accepts_value?(value) }
          .uniq
      next if group_names.empty?

      user = trigger["user"]
      existing_group_ids = GroupUser.where(user_id: user.id).pluck(:group_id).to_set

      Group
        .where(full_name: group_names, automatic: false)
        .group_by(&:full_name)
        .each_value do |groups|
          next if !groups.one?

          group = groups.first
          next if existing_group_ids.include?(group.id)

          group.add(user)
          GroupActionLogger.new(Discourse.system_user, group).log_add_user_to_group(user)
        end
    end
  end
end
