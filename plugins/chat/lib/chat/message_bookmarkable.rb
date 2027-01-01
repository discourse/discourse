# frozen_string_literal: true

module Chat
  class MessageBookmarkable < BaseBookmarkable
    def self.model
      Chat::Message
    end

    def self.serializer
      Chat::UserMessageBookmarkSerializer
    end

    def self.preload_associations
      [{ chat_channel: :chatable }]
    end

    def self.perform_custom_preload!(bookmarks, guardian)
      missing_bookmarks = bookmarks.select { |bookmark| bookmark.bookmarkable.nil? }
      return if missing_bookmarks.empty?

      messages_by_id =
        Chat::Message
          .with_deleted_threads
          .where(id: missing_bookmarks.map(&:bookmarkable_id))
          .includes(*preload_associations)
          .index_by(&:id)

      missing_bookmarks.each do |bookmark|
        message = messages_by_id[bookmark.bookmarkable_id]
        if message && message.chat_channel.present? &&
             guardian.can_see_chat_message_thread?(message)
          bookmark.association(:bookmarkable).target = message
        end
      end
    end

    def self.find_bookmarkable(bookmarkable_id, _guardian)
      Chat::Message.with_deleted_threads.find_by(id: bookmarkable_id)
    end

    def self.list_query(user, guardian)
      accessible_channel_ids = Chat::ChannelFetcher.all_secured_channel_ids(guardian)
      return if accessible_channel_ids.empty?

      joins =
        ActiveRecord::Base.public_send(
          :sanitize_sql_array,
          [
            "INNER JOIN chat_messages ON chat_messages.id = bookmarks.bookmarkable_id AND chat_messages.deleted_at IS NULL AND bookmarks.bookmarkable_type = ?",
            Chat::Message.polymorphic_name,
          ],
        )

      bookmarks =
        user
          .bookmarks_of_type(Chat::Message.polymorphic_name)
          .joins(joins)
          .where("chat_messages.chat_channel_id IN (?)", accessible_channel_ids)

      return bookmarks if guardian.is_staff?

      bookmarks.merge(visible_messages_scope(guardian))
    end

    def self.search_query(bookmarks, query, ts_query, &bookmarkable_search)
      bookmarkable_search.call(
        bookmarks,
        ActiveRecord::Base.sanitize_sql_array(["chat_messages.message ILIKE ?", query]),
      )
    end

    def self.validate_before_create(guardian, bookmarkable)
      if bookmarkable.blank? || !guardian.can_join_chat_channel?(bookmarkable.chat_channel) ||
           !guardian.can_see_chat_message_thread?(bookmarkable)
        raise Discourse::InvalidAccess
      end
    end

    def self.reminder_handler(bookmark)
      channel = bookmark.bookmarkable.chat_channel
      channel_type =
        (
          if channel.direct_message_channel? && !channel.direct_message_group?
            "direct_message"
          else
            "channel"
          end
        )

      send_reminder_notification(
        bookmark,
        data: {
          title:
            I18n.t(
              "chat.bookmarkable.notification_title_#{channel_type}",
              channel_name: channel.title(bookmark.user),
            ),
          bookmarkable_url: bookmark.bookmarkable.url,
        },
      )
    end

    def self.reminder_conditions(bookmark)
      guardian = bookmark.user.guardian
      bookmarkable = resolve_bookmarkable(bookmark, guardian)
      bookmarkable.present? && bookmarkable.chat_channel.present? &&
        can_see_bookmarkable?(guardian, bookmarkable)
    end

    def self.can_see?(guardian, bookmark)
      can_see_bookmarkable?(guardian, resolve_bookmarkable(bookmark, guardian))
    end

    def self.can_see_bookmarkable?(guardian, bookmarkable)
      return false if bookmarkable.blank? || bookmarkable.chat_channel.blank?

      guardian.can_join_chat_channel?(bookmarkable.chat_channel) &&
        guardian.can_see_chat_message_thread?(bookmarkable)
    end

    def self.resolve_bookmarkable(bookmark, guardian)
      return bookmark.bookmarkable if bookmark.bookmarkable.present?

      message =
        Chat::Message
          .with_deleted_threads
          .includes(*preload_associations)
          .find_by(id: bookmark.bookmarkable_id)
      if message.blank? || message.chat_channel.blank? ||
           !guardian.can_see_chat_message_thread?(message)
        return nil
      end

      bookmark.association(:bookmarkable).target = message
      message
    end
    private_class_method :resolve_bookmarkable

    def self.visible_scope(guardian)
      visible_messages_scope(guardian).joins(:chat_channel).merge(
        Chat::ChannelFetcher.allowed_channels(guardian),
      )
    end

    def self.visible_messages_scope(guardian)
      return Chat::Message.with_deleted_threads if guardian.is_staff?

      moderated_category_ids = guardian.moderated_category_ids.to_a
      return Chat::Message.all if moderated_category_ids.empty?

      moderated_channel_ids =
        Chat::Channel.where(
          chatable_type: Category.polymorphic_name,
          chatable_id: moderated_category_ids,
        ).select(:id)

      Chat::Message.or(
        Chat::Message.with_deleted_threads.where(chat_channel_id: moderated_channel_ids),
      )
    end
    private_class_method :visible_messages_scope

    def self.cleanup_deleted
      DB.query(<<~SQL, grace_time: 3.days.ago, bookmarkable_type: Chat::Message.polymorphic_name)
      DELETE FROM bookmarks b
      USING chat_messages cm
      WHERE b.bookmarkable_id = cm.id
      AND b.bookmarkable_type = :bookmarkable_type
      AND (cm.deleted_at < :grace_time)
    SQL
    end
  end
end
