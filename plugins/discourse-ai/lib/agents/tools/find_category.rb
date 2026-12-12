# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class FindCategory < Tool
        MAX_RESULTS = 10

        # Matches the parameter names of set_category_permissions.
        LEVEL_NAMES = {
          CategoryGroup.permission_types[:full] => "create_reply_see",
          CategoryGroup.permission_types[:create_post] => "reply_see",
          CategoryGroup.permission_types[:readonly] => "see",
        }.freeze

        COLUMN_NAMES = %w[
          id
          name
          slug
          url
          parent_category_id
          private
          permissions
          topic_count
          subcategory_count
        ].freeze

        def self.signature
          {
            name: name,
            description:
              "Finds categories by name or slug, including private ones, and returns each one's ID, URL, parent, whether it is private, access permissions for groups visible to the requester, and how many topics and subcategories it has. Use it to look up a category before changing its permissions or deleting it.",
            parameters: [
              {
                name: "query",
                description: "Part of the category's name or slug",
                type: "string",
                required: true,
              },
            ],
          }
        end

        def self.name
          "find_category"
        end

        # Results can include private categories, so the tool is only offered
        # to people who manage categories, in conversations nobody else reads.
        def self.available_for_context?(context)
          user = context&.user
          return false if !user || !user.guardian.can_create_category?

          private_conversation?(context)
        end

        def self.private_conversation?(context, user: context&.user)
          user ? private_members?(user, conversation_member_ids(context)) : false
        end

        def self.private_members?(user, member_ids)
          return false unless member_ids&.include?(user.id)

          # external bots can read conversations with their own api keys
          bot_ids = member_ids - [user.id, Discourse::SYSTEM_USER_ID]
          return true if bot_ids.empty?
          return false if bot_ids.any? { |id| User.human_user_id?(id) }

          trusted_ids = [
            *AiAgent.with_llm_replies.where(user_id: bot_ids).pluck(:user_id),
            *LlmModel.where(user_id: bot_ids).pluck(:user_id),
          ]
          (bot_ids - trusted_ids).empty?
        end

        # Who can read the conversation: the members of a private message or chat
        # direct message, or nil when it's open to more people than that.
        def self.conversation_member_ids(context)
          if context.channel_id.present?
            return if !defined?(Chat::Channel)
            channel = Chat::Channel.find_by(id: context.channel_id)
            return if !channel&.direct_message_channel?
            channel.allowed_user_ids
          elsif context.private_message? && context.topic_id
            AiBot::ForumReplyAudience.find(context.topic_id)&.bounded_member_ids
          end
        end

        def invoke
          if !self.class.available_for_context?(context)
            return error_response(I18n.t("discourse_ai.ai_bot.find_category.errors.not_allowed"))
          end

          query = parameters[:query].to_s.strip
          if query.blank?
            return error_response(I18n.t("discourse_ai.ai_bot.find_category.errors.no_query"))
          end

          categories = matching_categories(query)
          @last_count = categories.size

          if categories.empty?
            return(
              { rows: [], message: I18n.t("discourse_ai.ai_bot.find_category.no_results", query:) }
            )
          end

          { rows: rows(categories), column_names: COLUMN_NAMES }
        end

        private

        def description_args
          { count: @last_count || 0, query: parameters[:query].to_s }
        end

        def matching_categories(query)
          term = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"

          Category
            .secured(guardian)
            .where("categories.name ILIKE :term OR categories.slug ILIKE :term", term:)
            .includes(:parent_category, category_groups: :group)
            .order(
              Arel.sql(
                ActiveRecord::Base.sanitize_sql_array(
                  ["LOWER(categories.name) = ? DESC, categories.name", query.downcase],
                ),
              ),
            )
            .limit(MAX_RESULTS * 2)
            .select { |category| guardian.can_edit_category?(category) }
            .first(MAX_RESULTS)
        end

        def rows(categories)
          ids = categories.map(&:id)
          topic_counts =
            Topic
              .where(category_id: ids)
              .where.not(id: categories.map(&:topic_id).compact)
              .group(:category_id)
              .count
          subcategory_counts =
            Category
              .secured(guardian)
              .where(parent_category_id: ids)
              .group(:parent_category_id)
              .count
          visible_group_ids =
            Group
              .visible_groups(
                guardian.user,
                nil,
                include_everyone: true,
                include_pseudogroups: true,
              )
              .where(
                id: categories.flat_map { |category| category.category_groups.map(&:group_id) },
              )
              .ids
              .to_set

          categories.map do |category|
            [
              category.id,
              category.name,
              category.slug,
              "#{Discourse.base_url_no_prefix}#{category.url}",
              category.parent_category_id,
              category.read_restricted,
              describe_permissions(category, visible_group_ids),
              topic_counts[category.id] || 0,
              subcategory_counts[category.id] || 0,
            ]
          end
        end

        # A category without group permissions is open to everyone, unless it
        # is restricted, in which case only administrators can see it.
        def describe_permissions(category, visible_group_ids)
          groups = category.category_groups.select(&:group)
          if groups.empty?
            return category.read_restricted ? "administrators only" : "everyone: create_reply_see"
          end

          groups
            .select { |category_group| visible_group_ids.include?(category_group.group_id) }
            .sort_by do |category_group|
              [category_group.permission_type, category_group.group.name]
            end
            .map do |category_group|
              "#{category_group.group.name}: #{LEVEL_NAMES[category_group.permission_type]}"
            end
            .join(", ")
        end
      end
    end
  end
end
