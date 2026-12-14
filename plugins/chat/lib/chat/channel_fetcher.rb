# frozen_string_literal: true

module Chat
  class ChannelFetcher
    MAX_PUBLIC_CHANNEL_RESULTS = 100

    # NOTE: this should always be > than `DIRECT_MESSAGE_CHANNELS_LIMIT` in `chat-channel-manager.js`
    MAX_DM_CHANNEL_RESULTS = 75

    # Match quality constants for search ranking (lower is better)
    MATCH_QUALITY_EXACT = 1
    MATCH_QUALITY_PREFIX = 2
    MATCH_QUALITY_PARTIAL = 3

    DEFAULT_MATCH_QUALITY_SELECT = "chat_channels.*, #{MATCH_QUALITY_PARTIAL} AS match_quality"

    def self.structured(guardian, include_threads: false)
      memberships = guardian.user ? Chat::ChannelMembershipManager.all_for_user(guardian.user) : []

      public_channels = secured_public_channels(guardian, status: :open, following: true)
      direct_message_channels = []

      if guardian.user
        direct_message_channels = secured_direct_message_channels(guardian.user.id, guardian)

        if public_channels.size == MAX_PUBLIC_CHANNEL_RESULTS
          public_channels |= secured_starred_public_channels(guardian)
        end

        if direct_message_channels.size == MAX_DM_CHANNEL_RESULTS
          direct_message_channels |=
            secured_starred_direct_message_channels(guardian.user.id, guardian)
        end
      end

      {
        public_channels:,
        direct_message_channels:,
        memberships:,
        tracking:
          tracking_state(
            public_channels.map(&:id) + direct_message_channels.map(&:id),
            guardian,
            include_threads:,
          ),
      }
    end

    def self.all_secured_channel_ids(guardian, following: true)
      allowed_channel_ids_sql = generate_allowed_channel_ids_sql(guardian)

      return DB.query_single(allowed_channel_ids_sql) if !following

      DB.query_single(<<~SQL, user_id: guardian.user.id)
        SELECT chat_channel_id
        FROM user_chat_channel_memberships
        WHERE user_chat_channel_memberships.user_id = :user_id
        AND user_chat_channel_memberships.chat_channel_id IN (#{allowed_channel_ids_sql})
      SQL
    end

    def self.allowed_channels(guardian)
      return Chat::Channel.none if !guardian.can_chat?

      categories =
        DiscoursePluginRegistry.apply_modifier(
          :chat_channel_fetcher_category_channels_query,
          allowed_categories(guardian).secured(guardian).where(
            "categories.id = chat_channels.chatable_id",
          ),
          guardian,
        )
      direct_messages =
        Chat::DirectMessageUser.where(user_id: guardian.user&.id).where(
          "direct_message_users.direct_message_channel_id = chat_channels.chatable_id",
        )

      Chat::Channel.where(<<~SQL)
        (chat_channels.chatable_type = 'Category' AND #{Notification::Feed.exists(categories)})
        OR (chat_channels.chatable_type = 'DirectMessage' AND #{Notification::Feed.exists(direct_messages)})
      SQL
    end

    def self.allowed_categories(guardian)
      if guardian.anonymous? && Chat.anonymous_public_channel_access_allowed?
        Category.secured(guardian)
      else
        manageable_ids = guardian.category_private_space_manage_ids
        postable = Category.post_create_allowed(guardian)
        return postable if manageable_ids.empty?

        Category.where(id: postable.select(:id)).or(Category.where(id: manageable_ids))
      end
    end

    def self.generate_allowed_channel_ids_sql(guardian, exclude_dm_channels: false)
      category_channel_sql =
        allowed_categories(guardian).joins(
          "INNER JOIN chat_channels ON chat_channels.chatable_id = categories.id AND chat_channels.chatable_type = 'Category'",
        ).select("chat_channels.id")

      category_channel_sql =
        DiscoursePluginRegistry.apply_modifier(
          :chat_channel_fetcher_category_channels_query,
          category_channel_sql,
          guardian,
        ).to_sql

      dm_channel_sql = ""

      if !exclude_dm_channels && guardian.user
        dm_channel_sql = <<~SQL
      UNION

      -- secured direct message chat channels
      #{
          Chat::Channel
            .select(:id)
            .joins(
              "INNER JOIN direct_message_channels ON direct_message_channels.id = chat_channels.chatable_id
               AND chat_channels.chatable_type = 'DirectMessage'
               INNER JOIN direct_message_users ON direct_message_users.direct_message_channel_id = direct_message_channels.id",
            )
            .where("direct_message_users.user_id = :user_id", user_id: guardian.user.id)
            .to_sql
        }
      SQL
      end

      <<~SQL
        -- secured category chat channels
        #{category_channel_sql}
        #{dm_channel_sql}
      SQL
    end

    def self.secured_public_channel_slug_lookup(guardian, slugs)
      allowed_channel_ids = generate_allowed_channel_ids_sql(guardian, exclude_dm_channels: true)

      Chat::Channel
        .with_categories
        .where(chatable_type: Chat::Channel.public_channel_chatable_types)
        .where("chat_channels.id IN (#{allowed_channel_ids})")
        .where("chat_channels.slug IN (:slugs)", slugs:)
    end

    def self.secured_public_channel_search(guardian, options = {})
      return ::Chat::Channel.none if !SiteSetting.enable_public_channels

      allowed_channel_ids = generate_allowed_channel_ids_sql(guardian, exclude_dm_channels: true)

      channels =
        Chat::Channel.includes(
          last_message: [:uploads],
          chatable: %i[
            topic_only_relative_url
            uploaded_background
            uploaded_background_dark
            uploaded_logo
            uploaded_logo_dark
          ],
        )
      channels = channels.includes(:chat_channel_archive) if options[:include_archives]

      extra_includes =
        DiscoursePluginRegistry.apply_modifier(:chat_channel_fetcher_public_includes, [])
      channels = channels.includes(*extra_includes) if extra_includes.present?

      channels =
        channels
          .with_categories
          .where(chatable_type: Chat::Channel.public_channel_chatable_types)
          .where("chat_channels.id IN (#{allowed_channel_ids})")

      channels = channels.where(status: options[:status]) if options[:status].present?

      if options[:chatable_id].present? &&
           Chat::Channel.public_channel_chatable_types.include?(options[:chatable_type])
        filter_chatable = options[:chatable_type].constantize&.find_by_id(options[:chatable_id])
        if filter_chatable.present? && guardian.can_see_chatable?(filter_chatable)
          chatable_ids =
            if options[:include_subcategories] && options[:chatable_type] == "Category"
              Category.subcategory_ids(options[:chatable_id].to_i)
            else
              [options[:chatable_id]]
            end

          channels =
            channels.where(chatable_id: chatable_ids, chatable_type: options[:chatable_type])
        end
      end

      if options[:filter].present?
        filter_term = options[:filter].downcase
        like_term = Chat::Channel.sanitize_sql_like(filter_term)

        if options.key?(:match_filter_on_starts_with)
          filter_sql = options[:match_filter_on_starts_with] ? "#{like_term}%" : "%#{like_term}%"
          category_filter =
            (options[:filter_on_category_name] ? "OR categories.name ILIKE :filter" : "")

          channels =
            channels.where(
              "chat_channels.name ILIKE :filter OR chat_channels.slug ILIKE :filter #{category_filter}",
              filter: filter_sql,
            )

          channels = channels.select(DEFAULT_MATCH_QUALITY_SELECT)
          channels = channels.order("chat_channels.name ASC, categories.name ASC")
        else
          escaped_exact = Chat::Channel.connection.quote(filter_term)
          escaped_prefix = Chat::Channel.connection.quote("#{like_term}%")
          category_filter =
            (options[:filter_on_category_name] ? "OR categories.name ILIKE :partial" : "")

          channels =
            channels.where(
              <<~SQL,
                LOWER(chat_channels.name) = :exact
                OR LOWER(chat_channels.name) LIKE :prefix
                OR LOWER(chat_channels.name) LIKE :partial
                OR LOWER(chat_channels.slug) = :exact
                OR LOWER(chat_channels.slug) LIKE :prefix
                OR LOWER(chat_channels.slug) LIKE :partial
                #{category_filter}
              SQL
              exact: filter_term,
              prefix: "#{like_term}%",
              partial: "%#{like_term}%",
            )

          select_sql = <<~SQL
            chat_channels.*,
            CASE
              WHEN LOWER(chat_channels.name) = #{escaped_exact} OR LOWER(chat_channels.slug) = #{escaped_exact} THEN #{MATCH_QUALITY_EXACT}
              WHEN LOWER(chat_channels.name) LIKE #{escaped_prefix} OR LOWER(chat_channels.slug) LIKE #{escaped_prefix} THEN #{MATCH_QUALITY_PREFIX}
              ELSE #{MATCH_QUALITY_PARTIAL}
            END AS match_quality
          SQL

          channels = channels.select(select_sql)
          channels =
            channels.order("match_quality ASC, chat_channels.name ASC, categories.name ASC")
        end
      else
        channels = channels.select(DEFAULT_MATCH_QUALITY_SELECT)
        channels = channels.order("LOWER(chat_channels.name) ASC")
      end

      if options.key?(:slugs)
        channels = channels.where("chat_channels.slug IN (:slugs)", slugs: options[:slugs])
      end

      if options.key?(:following) && guardian.user
        if options[:following]
          channels =
            channels.joins(:user_chat_channel_memberships).where(
              user_chat_channel_memberships: {
                user_id: guardian.user.id,
                following: true,
              },
            )

          if options[:starred]
            channels = channels.where(user_chat_channel_memberships: { starred: true })
          end
        else
          channels =
            channels.where(
              "chat_channels.id NOT IN (SELECT chat_channel_id FROM user_chat_channel_memberships uccm WHERE uccm.chat_channel_id = chat_channels.id AND following IS TRUE AND user_id = ?)",
              guardian.user.id,
            )
        end
      end

      options[:limit] = (options[:limit] || MAX_PUBLIC_CHANNEL_RESULTS).to_i.clamp(
        1,
        MAX_PUBLIC_CHANNEL_RESULTS,
      )
      options[:offset] = [options[:offset].to_i, 0].max

      channels.limit(options[:limit]).offset(options[:offset])
    end

    def self.secured_starred_public_channels(guardian)
      secured_public_channels(guardian, status: :open, following: true, starred: true)
    end

    def self.secured_public_channels(guardian, options = { following: true })
      channels =
        secured_public_channel_search(
          guardian,
          options.merge(include_archives: true, filter_on_category_name: true),
        )

      channels = channels.includes(:pinned_messages)
      channels = channels.to_a
      preload_custom_fields_for(channels)
      channels
    end

    def self.preload_custom_fields_for(channels)
      Category.preload_custom_fields(
        channels
          .select { |c| c.chatable_type == "Category" || c.chatable_type == "category" }
          .map(&:chatable),
        Site.preloaded_category_custom_fields,
      )
    end

    def self.secured_direct_message_channels(user_id, guardian)
      secured_direct_message_channels_search(user_id, guardian, following: true)
    end

    def self.secured_starred_direct_message_channels(user_id, guardian)
      secured_direct_message_channels_search(user_id, guardian, following: true, starred: true)
    end

    def self.secured_direct_message_channels_search(user_id, guardian, options = {})
      scoped_channels =
        Chat::Channel
          .joins(
            "INNER JOIN direct_message_channels ON direct_message_channels.id = chat_channels.chatable_id AND chat_channels.chatable_type = 'DirectMessage'",
          )
          .joins(
            "INNER JOIN direct_message_users ON direct_message_users.direct_message_channel_id = direct_message_channels.id",
          )
          .where("direct_message_users.user_id = :user_id", user_id:)

      query =
        Chat::Channel
          .strict_loading
          .where(id: scoped_channels)
          .includes(
            last_message: [:uploads],
            chatable: [{ direct_message_users: [user: %i[user_option group_users]] }, :users],
          )
          .joins(
            "LEFT JOIN chat_messages last_message ON last_message.id = chat_channels.last_message_id",
          )

      query = query.includes(chatable: [{ users: :user_status }]) if SiteSetting.enable_user_status
      query = query.includes(:pinned_messages)

      if options[:filter]
        filter_term = options[:filter].downcase
        like_term = Chat::Channel.sanitize_sql_like(filter_term)
        escaped_exact = Chat::Channel.connection.quote(filter_term)
        escaped_prefix = Chat::Channel.connection.quote("#{like_term}%")

        query =
          query.joins(user_chat_channel_memberships: :user).where(
            <<~SQL,
              users.username_lower = :exact
              OR users.username_lower LIKE :prefix
              OR users.username_lower LIKE :partial
              OR LOWER(chat_channels.name) LIKE :partial
              OR LOWER(chat_channels.slug) LIKE :partial
            SQL
            exact: filter_term,
            prefix: "#{like_term}%",
            partial: "%#{like_term}%",
          )

        # MIN() gives us the best match among all participants
        # If ANY participant is an exact match, match_quality = MATCH_QUALITY_EXACT
        select_sql = <<~SQL
          chat_channels.*,
          MIN(
            CASE
              WHEN users.username_lower = #{escaped_exact} THEN #{MATCH_QUALITY_EXACT}
              WHEN users.username_lower LIKE #{escaped_prefix} THEN #{MATCH_QUALITY_PREFIX}
              ELSE #{MATCH_QUALITY_PARTIAL}
            END
          ) AS match_quality
        SQL

        query = query.select(select_sql)
      else
        query = query.select(DEFAULT_MATCH_QUALITY_SELECT)
      end

      if options.key?(:following)
        following_params = { user_id: }
        following_params[:following] = options[:following] if options[:following].present?
        following_params[:starred] = true if options[:starred]
        query =
          query.joins(:user_chat_channel_memberships).where(
            user_chat_channel_memberships: following_params,
          )
      end

      query = query.limit(MAX_DM_CHANNEL_RESULTS).group("chat_channels.id", "last_message.id")

      if options[:filter]
        query = query.order("match_quality ASC, last_message.created_at DESC NULLS LAST")
      else
        query = query.order("last_message.created_at DESC NULLS LAST")
      end

      channels = query.to_a

      preload_fields =
        User.allowed_user_custom_fields(guardian) +
          UserField.all.pluck(:id).map { |fid| "#{User::USER_FIELD_PREFIX}#{fid}" }

      User.preload_custom_fields(
        channels.flat_map { it.chatable.direct_message_users.map(&:user).compact },
        preload_fields,
      )

      channels
    end

    def self.tracking_state(channel_ids, guardian, include_threads: false)
      return Chat::TrackingStateReport.new if guardian.anonymous?

      Chat::TrackingState.call(
        guardian:,
        params: {
          include_missing_memberships: true,
          channel_ids:,
          include_threads:,
        },
      ).report
    end

    def self.unreads_total(guardian)
      result = 0

      public_channels = secured_public_channels(guardian, status: :open, following: true)
      publics = tracking_state(public_channels.map(&:id), guardian, include_threads: true)
      publics.channel_tracking.each_value { |channel_info| result += channel_info[:mention_count] }

      direct_message_channels = secured_direct_message_channels(guardian.user.id, guardian)
      directs = tracking_state(direct_message_channels.map(&:id), guardian)
      directs.channel_tracking.each_value { |channel_info| result += channel_info[:unread_count] }

      result
    end

    def self.find_with_access_check(channel_id_or_slug, guardian)
      base_channel_relation = Chat::Channel.includes(:chatable)

      if guardian.is_staff?
        base_channel_relation = base_channel_relation.includes(:chat_channel_archive)
      end

      chat_channel = base_channel_relation.find_by_id_or_slug(channel_id_or_slug)

      raise Discourse::NotFound if chat_channel.blank?
      raise Discourse::InvalidAccess if !guardian.can_access_chat_channel?(chat_channel)

      chat_channel
    end
  end
end
