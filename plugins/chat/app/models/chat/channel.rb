# frozen_string_literal: true

module Chat
  class Channel < ActiveRecord::Base
    include Trashable
    include TypeMappable
    include HasCustomFields

    self.table_name = "chat_channels"

    SLUG_MAX_LENGTH = 100
    AUTO_JOIN_CACHE_KEY = "has_auto_join_category_channels"
    AUTO_JOIN_CACHE_TTL = 60.0
    private_constant :AUTO_JOIN_CACHE_KEY, :AUTO_JOIN_CACHE_TTL

    belongs_to :chatable, polymorphic: true
    belongs_to :direct_message,
               class_name: "Chat::DirectMessage",
               foreign_key: :chatable_id,
               inverse_of: :direct_message_channel,
               optional: true

    has_many :chat_messages, class_name: "Chat::Message", foreign_key: :chat_channel_id
    has_many :user_chat_channel_memberships,
             class_name: "Chat::UserChatChannelMembership",
             foreign_key: :chat_channel_id
    has_many :threads, class_name: "Chat::Thread", foreign_key: :channel_id
    has_one :chat_channel_archive, class_name: "Chat::ChannelArchive", foreign_key: :chat_channel_id
    belongs_to :last_message,
               class_name: "Chat::Message",
               foreign_key: :last_message_id,
               optional: true
    has_many :pinned_messages, class_name: "Chat::PinnedMessage", foreign_key: :chat_channel_id

    def last_message
      super || NullMessage.new
    end

    enum :status, { open: 0, read_only: 1, closed: 2, archived: 3 }, scopes: false

    validates :name,
              length: {
                maximum: Proc.new { SiteSetting.max_topic_title_length },
              },
              presence: true,
              allow_nil: true
    validates :description, length: { maximum: 500 }
    validates :chatable_type, length: { maximum: 100 }
    validates :type, length: { maximum: 100 }
    validates :slug, length: { maximum: SLUG_MAX_LENGTH }
    validates :emoji, length: { maximum: 100 }
    validate :ensure_slug_ok, if: :slug_changed?
    before_validation :generate_auto_slug
    after_update :enqueue_channel_hashtag_remap, if: :saved_change_to_slug?
    after_destroy :clear_auto_join_cache, if: -> { auto_join_users? || auto_join_users_in_database }
    after_save :clear_auto_join_cache_if_needed
    after_commit :clear_homepage_anon_cache,
                 on: :update,
                 if: -> { saved_change_to_slug? || saved_change_to_status? }

    scope :with_categories,
          -> do
            joins(
              "LEFT JOIN categories ON categories.id = chat_channels.chatable_id AND chat_channels.chatable_type = 'Category'",
            )
          end
    scope :public_channels,
          -> do
            with_categories
              .where(chatable_type: public_channel_chatable_types)
              .where.not(categories: { id: nil })
          end

    delegate :empty?, to: :chat_messages, prefix: true

    class << self
      def sti_class_mapping =
        {
          "CategoryChannel" => Chat::CategoryChannel,
          "DirectMessageChannel" => Chat::DirectMessageChannel,
        }

      def polymorphic_class_mapping = { "DirectMessage" => Chat::DirectMessage }

      def editable_statuses
        statuses.filter { |k, _| !%w[read_only archived].include?(k) }
      end

      def public_channel_chatable_types
        %w[Category]
      end

      def direct_channel_chatable_types
        %w[DirectMessage]
      end

      def chatable_types
        public_channel_chatable_types + direct_channel_chatable_types
      end

      def find_by_id_or_slug(id)
        with_categories.find_by(
          "chat_channels.id = :id OR categories.slug = :slug OR chat_channels.slug = :slug",
          id: Integer(id, exception: false),
          slug: id.to_s.downcase,
        )
      end

      def has_auto_join_category_channels?
        auto_join_cache.fetch_local(AUTO_JOIN_CACHE_KEY, ttl: AUTO_JOIN_CACHE_TTL) do
          DB.query_single(<<~SQL).present?
            SELECT 1
            FROM chat_channels
            WHERE deleted_at IS NULL
              AND chatable_type = 'Category'
              AND auto_join_users = TRUE
            LIMIT 1
          SQL
        end
      end

      def clear_auto_join_cache!
        auto_join_cache.clear
      end

      def clear_local_auto_join_cache!
        auto_join_cache.clear_local!
      end

      private

      def auto_join_cache
        return Chat::Channel.send(:auto_join_cache) if self != Chat::Channel
        @auto_join_cache ||= DistributedCache.new("chat_auto_join_category_channels")
      end
    end

    statuses.keys.each do |status|
      define_method("#{status}!") { |acting_user| change_status(acting_user, status.to_sym) }
    end

    %i[
      category_channel?
      direct_message_channel?
      direct_message_group?
      public_channel?
      chatable_has_custom_fields?
      read_restricted?
    ].each { |name| define_method(name) { false } }

    %i[allowed_user_ids allowed_group_ids chatable_url].each { |name| define_method(name) { nil } }

    def trash!(trashed_by = nil)
      should_clear = auto_join_users? || auto_join_users_in_database
      super.tap { clear_auto_join_cache if should_clear }
    end

    def recover!
      super.tap { clear_auto_join_cache }
    end

    def enqueue_channel_hashtag_remap
      return if !public_channel? || trashed?

      old_ref = slug_before_last_save
      return if old_ref.blank? || old_ref.casecmp?(slug.to_s)

      HashtagRemapper.enqueue([{ type: Chat::ChannelHashtagDataSource.type, id:, old_ref: }])
    end

    # The anonymous site data caches the homepage path, which depends on the
    # slug and on the channel being available.
    def clear_homepage_anon_cache
      Site.clear_anon_cache! if SiteSetting.chat_homepage_channel.to_s == id.to_s
    end

    def ensure_slug_ok
      if self.slug.present?
        # if we don't unescape it first we strip the % from the encoded version
        slug = SiteSetting.slug_generation_method == "encoded" ? CGI.unescape(self.slug) : self.slug
        self.slug = Slug.for(slug, "", method: :encoded)

        if self.slug.blank?
          errors.add(:slug, :invalid)
        elsif SiteSetting.slug_generation_method == "ascii" && !CGI.unescape(self.slug).ascii_only?
          errors.add(:slug, I18n.t("chat.category_channel.errors.slug_contains_non_ascii_chars"))
        elsif duplicate_slug?
          errors.add(:slug, I18n.t("chat.category_channel.errors.is_already_in_use"))
        end
      end
    end

    def membership_for(user)
      if user_chat_channel_memberships.loaded?
        user_chat_channel_memberships.detect { |m| m.user_id == user.id }
      else
        user_chat_channel_memberships.find_by(user: user)
      end
    end

    def add(user)
      Chat::ChannelMembershipManager.new(self).follow(user)
    end

    def remove(user)
      Chat::ChannelMembershipManager.new(self).unfollow(user)
    end

    def leave(user)
      remove(user)
    end

    def pinned_messages_count
      pinned_messages.size
    end

    def url
      "#{Discourse.base_url}/chat/c/#{slug.presence || "-"}/#{id}"
    end

    def relative_url
      "#{Discourse.base_path}/chat/c/#{slug.presence || "-"}/#{id}"
    end

    def update_last_message_id!
      update!(last_message_id: latest_not_deleted_message_id)
    end

    def self.ensure_consistency!
      update_message_counts
      update_user_counts
    end

    def joined_by?(user)
      user.user_chat_channel_memberships.strict_loading.any? do |membership|
        predicate = membership.chat_channel_id == id
        predicate = predicate && membership.following if public_channel?
        predicate
      end
    end

    def self.update_message_counts
      # NOTE: Chat::Channel#messages_count is not updated every time
      # a message is created or deleted in a channel, so it should not
      # be displayed in the UI. It is updated eventually via Jobs::Chat::PeriodicalUpdates
      DB.exec <<~SQL
        UPDATE chat_channels channels
        SET messages_count = subquery.messages_count
        FROM (
          SELECT COUNT(*) AS messages_count, chat_channel_id
          FROM chat_messages
          WHERE chat_messages.deleted_at IS NULL
          GROUP BY chat_channel_id
        ) subquery
        WHERE channels.id = subquery.chat_channel_id
        AND channels.deleted_at IS NULL
        AND subquery.messages_count != channels.messages_count
      SQL
    end

    def self.update_user_counts
      updated_channel_ids = DB.query_single(<<~SQL, statuses: [statuses[:open], statuses[:closed]])
        UPDATE chat_channels channels
        SET user_count = subquery.user_count, user_count_stale = false
        FROM (
          SELECT COUNT(DISTINCT user_chat_channel_memberships.id) AS user_count, user_chat_channel_memberships.chat_channel_id
          FROM user_chat_channel_memberships
          INNER JOIN users ON users.id = user_chat_channel_memberships.user_id
          WHERE users.active
            AND (users.suspended_till IS NULL OR users.suspended_till <= CURRENT_TIMESTAMP)
            AND NOT users.staged
            AND user_chat_channel_memberships.following
            and users.id > 0
          GROUP BY user_chat_channel_memberships.chat_channel_id
        ) subquery
        WHERE channels.id = subquery.chat_channel_id
        AND channels.deleted_at IS NULL
        AND subquery.user_count != channels.user_count
        AND channels.status IN (:statuses)
        RETURNING channels.id;
      SQL

      Chat::Channel
        .where(id: updated_channel_ids)
        .find_each { |channel| ::Chat::Publisher.publish_chat_channel_metadata(channel) }
    end

    def latest_not_deleted_message_id(anchor_message_id: nil)
      messages = Chat::Message.where(chat_channel_id: id).where(deleted_at: nil).channel_stream
      messages = messages.where("chat_messages.id < ?", anchor_message_id) if anchor_message_id
      messages.order(created_at: :desc, id: :desc).limit(1).pluck(:id).first
    end

    def mark_all_threads_as_read(user: nil)
      return if !threading_enabled

      params = { channel_id: id }
      user_condition = ""

      if user
        params[:user_id] = user.id
        user_condition = "AND user_chat_thread_memberships.user_id = :user_id"
      end

      DB.exec(<<~SQL, params)
        UPDATE user_chat_thread_memberships
        SET last_read_message_id = chat_threads.last_message_id
        FROM chat_threads
        WHERE user_chat_thread_memberships.thread_id = chat_threads.id
        AND chat_threads.channel_id = :channel_id
        #{user_condition}
        AND (
          user_chat_thread_memberships.last_read_message_id < chat_threads.last_message_id OR
          user_chat_thread_memberships.last_read_message_id IS NULL
        )
      SQL
    end

    private

    def change_status(acting_user, target_status)
      return if !Guardian.new(acting_user).can_change_channel_status?(self, target_status)
      update!(status: target_status)
      log_channel_status_change(acting_user: acting_user)
    end

    def log_channel_status_change(acting_user:)
      DiscourseEvent.trigger(
        :chat_channel_status_change,
        channel: self,
        old_status: status_previously_was,
        new_status: status,
      )

      StaffActionLogger.new(acting_user).log_custom(
        "chat_channel_status_change",
        {
          chat_channel_id: id,
          chat_channel_name: name,
          previous_value: status_previously_was,
          new_value: status,
          category_id: category_channel? ? chatable_id : nil,
        },
      )

      Chat::Publisher.publish_channel_status(self)
    end

    def clear_auto_join_cache_if_needed
      if saved_change_to_auto_join_users? || saved_change_to_chatable_type? ||
           saved_change_to_deleted_at? || (previously_new_record? && auto_join_users?)
        clear_auto_join_cache
      end
    end

    def clear_auto_join_cache
      Chat::Channel.clear_auto_join_cache!
    end

    def duplicate_slug?
      Chat::Channel.where(slug: slug).where.not(id: id).any?
    end
  end
end

# == Schema Information
#
# Table name: chat_channels
#
#  id                          :bigint           not null, primary key
#  allow_channel_wide_mentions :boolean          default(TRUE), not null
#  auto_join_users             :boolean          default(FALSE), not null
#  chatable_type               :string           not null
#  delete_after_seconds        :integer
#  deleted_at                  :datetime
#  description                 :text
#  emoji                       :string
#  messages_count              :integer          default(0), not null
#  name                        :string
#  slug                        :string
#  status                      :integer          default("open"), not null
#  threading_enabled           :boolean          default(FALSE), not null
#  type                        :string
#  user_count                  :integer          default(0), not null
#  user_count_stale            :boolean          default(FALSE), not null
#  created_at                  :datetime         not null
#  updated_at                  :datetime         not null
#  chatable_id                 :bigint           not null
#  deleted_by_id               :integer
#  featured_in_category_id     :integer
#  last_message_id             :bigint
#
# Indexes
#
#  index_chat_channels_on_chatable_id                    (chatable_id)
#  index_chat_channels_on_chatable_id_and_chatable_type  (chatable_id,chatable_type)
#  index_chat_channels_on_last_message_id                (last_message_id)
#  index_chat_channels_on_messages_count                 (messages_count)
#  index_chat_channels_on_slug                           (slug) UNIQUE WHERE ((slug)::text <> ''::text)
#  index_chat_channels_on_status                         (status)
#
