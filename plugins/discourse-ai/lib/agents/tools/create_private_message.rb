# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreatePrivateMessage < PrivateMessageWriteTool
        def self.name
          "discourse_create_private_message"
        end

        def self.translation_key
          "create_private_message"
        end

        def self.signature
          signature_with_schema(
            description: "Send a new personal message as the requesting user after approval.",
            parameters: [
              { name: "title", description: "Message subject", type: "string", required: true },
              {
                name: "raw",
                description: "Message content in Discourse Markdown",
                type: "string",
                required: true,
              },
              {
                name: "usernames",
                description: "Recipient usernames",
                type: "array",
                item_type: "string",
              },
              {
                name: "group_names",
                description: "Recipient group names",
                type: "array",
                item_type: "string",
              },
              {
                name: "email_addresses",
                description: "Recipient email addresses",
                type: "array",
                item_type: "string",
              },
              {
                name: "author_username",
                description: "Optional requester username",
                type: "string",
              },
            ],
          )
        end

        def validation_error
          error = super
          return error if error

          with_requester do |guardian|
            usernames = recipients!(:usernames, 60).map(&:downcase).uniq
            @approval_recipient_user_ids =
              User.where(username_lower: usernames).order(:id).pluck(:id)
            if @approval_recipient_user_ids.length != usernames.length
              return error_response(I18n.t("mcp.errors.user_not_found"))
            end

            @approval_recipient_group_ids = recipient_group_ids!(guardian)
            nil
          end
        end

        def parameters_for_approval
          super.merge(
            approval_recipient_user_ids: @approval_recipient_user_ids,
            approval_recipient_group_ids: @approval_recipient_group_ids,
          )
        end

        def invoke
          with_requester do |guardian|
            usernames = recipients!(:usernames, 60)
            user_ids = []
            if context.reviewable_id && usernames.present?
              user_ids = parameters[:approval_recipient_user_ids]
              return error_response(I18n.t("mcp.errors.user_not_found")) if user_ids.blank?
              usernames = []
            end
            group_ids = recipient_group_ids!(guardian)
            email_addresses = recipients!(:email_addresses, 254)
            unless email_addresses.all? { |address| valid_email?(address) }
              raise Discourse::InvalidParameters.new(:email_addresses)
            end
            post =
              PrivateMessageActions.create!(
                guardian:,
                title: required_text!(:title, 300),
                raw: required_text!(:raw, 30_000),
                usernames:,
                user_ids:,
                group_ids:,
                email_addresses:,
              )
            {
              id: post.id,
              topic_id: post.topic_id,
              post_number: post.post_number,
              slug: post.topic.slug,
              title: post.topic.title,
            }
          end
        end

        private

        def recipient_group_ids!(guardian)
          names = recipients!(:group_names, 100).map(&:downcase).uniq
          return [] if names.empty?

          groups =
            Group.visible_groups(
              guardian.user,
              nil,
              include_everyone: true,
              include_pseudogroups: true,
            )
          if context.reviewable_id
            approved_ids = parameters[:approval_recipient_group_ids]
            if approved_ids.blank?
              raise PrivateMessageActions::Error.new("mcp.errors.group_not_found")
            end

            groups = groups.where(id: approved_ids)
          else
            groups = groups.where("LOWER(groups.name) IN (?)", names)
          end

          recipients = groups.to_a
          unless recipients.size == names.size &&
                   recipients.all? { |group| guardian.can_send_private_message?(group) }
            raise PrivateMessageActions::Error.new("mcp.errors.group_not_found")
          end
          recipients.map(&:id)
        end

        def recipients!(name, limit)
          values = parameters.fetch(name, [])
          unless values.is_a?(Array) && values.length <= 100 &&
                   values.all? { |value| value.is_a?(String) && value.length.between?(1, limit) }
            raise Discourse::InvalidParameters.new(name)
          end
          values
        end
      end
    end
  end
end
