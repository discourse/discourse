# frozen_string_literal: true

DiscourseAutomation::Scriptable.add(DiscourseAutomation::Scripts::POST) do
  version 1

  placeholder :creator_username

  field :creator, component: :user
  field :creator, component: :user, triggerable: :user_updated, accepted_contexts: [:updated_user]

  field :topic, component: :text, required: true
  field :post, component: :post, required: true, accepts_placeholders: true

  placeholder :creator_username
  placeholder :updated_user_username, triggerable: :user_updated
  placeholder :updated_user_name, triggerable: :user_updated

  triggerables %i[recurring point_in_time user_updated]

  script do |context, fields, automation|
    creator_field = fields["creator"] || {}
    creator =
      if Array(creator_field["user_ids"]).first.to_i == 0 &&
           creator_field["value"] == "updated_user"
        context_user = context["user"]
        context_user ? (User.find_by(id: context_user.id) || context_user) : Discourse.system_user
      else
        utils.resolve_actor(creator_field)
      end
    creator_username = creator&.username

    topic_id = fields.dig("topic", "value")
    post_raw = fields.dig("post", "value")

    placeholders = { creator_username: creator_username }.merge(context["placeholders"] || {})
    topic = Topic.find_by(id: topic_id)

    if !topic
      DiscourseAutomation::Logger.warn("topic with id: `#{topic_id}` was not found")
      next
    end

    if topic.closed? || topic.archived?
      DiscourseAutomation::Logger.warn("topic with id: `#{topic_id}` is closed or archived")
      next
    end

    if context["kind"] == DiscourseAutomation::Triggers::USER_UPDATED
      user = context["user"]
      user_data = context["user_data"]
      user_profile_data = user_data[:profile_data] || {}
      user_custom_fields = {}
      user_data[:custom_fields]&.each do |k, v|
        user_custom_fields[k.gsub(/\s+/, "_").underscore] = v
      end
      user = User.find(context["user"].id)
      placeholders["username"] = user.username
      placeholders["name"] = user.name
      placeholders["updated_user_username"] = user.username
      placeholders["updated_user_name"] = user.name
      placeholders = placeholders.merge(user_profile_data, user_custom_fields)
    end

    template = post_raw
    post_raw = utils.apply_placeholders(template, placeholders)

    if !creator
      DiscourseAutomation::Logger.warn("creator with username: `#{creator_username}` was not found")
      next
    end

    post_creator =
      PostCreator.new(creator, topic_id:, raw: post_raw, user_submitted: post_raw == template)
    new_post = post_creator.create
    if new_post.blank? || post_creator.errors.present?
      DiscourseAutomation::Logger.error(
        "Failed to create post in topic #{topic_id}: #{post_creator.errors.full_messages.join(", ")}",
      )
      next
    end

    if context["kind"] == DiscourseAutomation::Triggers::USER_UPDATED && new_post.persisted?
      user.user_custom_fields.create(name: automation.name, value: "true")
    end
  end
end
