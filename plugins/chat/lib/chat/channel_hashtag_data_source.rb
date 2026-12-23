# frozen_string_literal: true

module Chat
  class ChannelHashtagDataSource
    def self.enabled?
      SiteSetting.enable_public_channels
    end

    def self.icon
      "comment"
    end

    def self.type
      "channel"
    end

    def self.ref_for(channel_id)
      Chat::CategoryChannel.where(id: channel_id, deleted_at: nil).pick(:slug)
    end

    def self.channel_to_hashtag_item(guardian, channel)
      HashtagAutocompleteService::HashtagItem.new.tap do |item|
        item.text = channel.title
        item.description = channel.description
        item.slug = channel.slug
        item.icon = icon
        item.emoji = channel.emoji
        item.style_type = channel.emoji.present? ? "emoji" : "icon"
        item.colors = [channel.category.color] if channel.category_channel?
        item.relative_url = channel.relative_url
        item.type = "channel"
        item.id = channel.id
      end
    end

    def self.find_by_ids(guardian, ids)
      allowed_channel_ids_sql =
        Chat::ChannelFetcher.generate_allowed_channel_ids_sql(guardian, exclude_dm_channels: true)

      Chat::Channel
        .where(id: ids)
        .where("id IN (#{allowed_channel_ids_sql})")
        .map { |channel| channel_to_hashtag_item(guardian, channel) }
    end

    def self.visible_ids_for_group_sets(ids:, group_id_sets:)
      return [] if ids.blank? || !SiteSetting.chat_enabled || !SiteSetting.enable_public_channels

      allowed_group_ids = Chat.allowed_group_ids
      unless group_id_sets.all? { |group_ids|
               HashtagAudience.group_set_matches?(group_ids:, allowed_group_ids:)
             }
        return []
      end

      category_scope = Category.all
      group_id_sets.each do |group_ids|
        category_scope =
          category_scope.where(id: Category.post_create_allowed_for_groups(group_ids).select(:id))
      end

      relation =
        Chat::Channel.where(id: ids, chatable_type: "Category").where(
          chatable_id: category_scope.select(:id),
        )

      relation =
        DiscoursePluginRegistry.apply_modifier(
          :chat_channel_fetcher_category_channels_query,
          relation,
          Guardian.new,
        )

      relation.pluck(:id)
    end

    def self.lookup(guardian, slugs)
      return [] if !guardian.can_chat?
      Chat::ChannelFetcher
        .secured_public_channel_slug_lookup(guardian, slugs)
        .map { |channel| channel_to_hashtag_item(guardian, channel) }
    end

    def self.search(
      guardian,
      term,
      limit,
      condition = HashtagAutocompleteService.search_conditions[:contains]
    )
      return [] if !guardian.can_chat?
      Chat::ChannelFetcher
        .secured_public_channel_search(
          guardian,
          filter: term,
          limit: limit,
          match_filter_on_starts_with:
            condition == HashtagAutocompleteService.search_conditions[:starts_with],
        )
        .map { |channel| channel_to_hashtag_item(guardian, channel) }
    end

    def self.search_sort(search_results, _)
      search_results.sort_by { |result| result.text.downcase }
    end

    def self.search_without_term(guardian, limit)
      return [] if !guardian.can_chat?
      allowed_channel_ids_sql =
        Chat::ChannelFetcher.generate_allowed_channel_ids_sql(guardian, exclude_dm_channels: true)
      Chat::Channel
        .joins(
          "INNER JOIN user_chat_channel_memberships
            ON user_chat_channel_memberships.chat_channel_id = chat_channels.id
            AND user_chat_channel_memberships.user_id = #{guardian.user.id}
            AND user_chat_channel_memberships.following = true",
        )
        .where("chat_channels.id IN (#{allowed_channel_ids_sql})")
        .order(messages_count: :desc)
        .limit(limit)
        .map { |channel| channel_to_hashtag_item(guardian, channel) }
    end
  end
end
