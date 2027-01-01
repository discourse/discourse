# frozen_string_literal: true

module Chat
  module CategoryExtension
    extend ActiveSupport::Concern

    include Chat::Chatable

    prepended do
      has_one :category_channel,
              as: :chatable,
              class_name: "Chat::CategoryChannel",
              dependent: :destroy
      has_many :category_channels,
               class_name: "Chat::CategoryChannel",
               dependent: :destroy,
               foreign_key: %i[chatable_id chatable_type],
               inverse_of: :chatable
    end

    def cannot_delete_reason
      return I18n.t("category.cannot_delete.has_chat_channels") if category_channel
      super
    end

    def deletable_for_chat?
      return true if !category_channel
      category_channel.chat_messages.with_deleted_threads.empty?
    end
  end
end
