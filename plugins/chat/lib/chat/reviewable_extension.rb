# frozen_string_literal: true

module Chat
  module ReviewableExtension
    extend ActiveSupport::Concern

    prepended { include TypeMappable }

    class_methods do
      def sti_class_mapping = { "ReviewableChatMessage" => Chat::ReviewableMessage }
      def polymorphic_class_mapping = { "ChatMessage" => Chat::Message }

      def viewable_by(user, guardian: nil, **options)
        guardian ||= user&.guardian
        result = super(user, guardian:, **options)
        return result if user.blank? || user.admin?

        visible_channels = guardian.chat_channel_access.previewable_channels.select(:id)

        result.where(<<~SQL, chat_reviewable_type: Chat::ReviewableMessage.sti_name)
          NOT EXISTS (
            SELECT 1
            FROM chat_messages
            INNER JOIN chat_channels ON chat_channels.id = chat_messages.chat_channel_id
            WHERE reviewables.type = :chat_reviewable_type
              AND chat_messages.id = reviewables.target_id
              AND chat_channels.chatable_type = 'Category'
              AND chat_channels.id NOT IN (#{visible_channels.to_sql})
          )
        SQL
      end
    end
  end
end
