# frozen_string_literal: true

module Chat
  # Service responsible for creating a new category chat channel.
  #
  # @example
  #  Service::Chat::CreateCategoryChannel.call(
  #   guardian: guardian,
  #   params: {
  #     name: "SuperChannel",
  #     description: "This is the best channel",
  #     slug: "super-channel",
  #     category_id: category.id,
  #     threading_enabled: true,
  #   }
  #  )
  #
  class CreateCategoryChannel
    include Service::Base

    # @!method self.call(guardian:, params:)
    #   @param [Guardian] guardian
    #   @param [Hash] params
    #   @option params [String] :name
    #   @option params [String] :description
    #   @option params [String] :slug
    #   @option params [Boolean] :auto_join_users
    #   @option params [Integer] :category_id
    #   @option params [Boolean] :threading_enabled
    #   @option params [String] :emoji
    #   @return [Service::Base::Context]

    params do
      attribute :name, :string
      attribute :description, :string
      attribute :slug, :string
      attribute :category_id, :integer
      attribute :auto_join_users, :boolean, default: false
      attribute :threading_enabled, :boolean, default: false
      attribute :emoji, :string

      before_validation do
        self.auto_join_users = auto_join_users.presence || false
        self.threading_enabled = threading_enabled.presence || false
        self.emoji = emoji.presence
      end

      validates :category_id, presence: true
      validates :name, length: { maximum: SiteSetting.max_topic_title_length }
    end

    policy :can_create_channel
    policy :public_channels_enabled

    model :category
    policy :can_create_channel_in_category
    policy :delegated_create_is_ordinary
    policy :category_channel_does_not_exist

    transaction do
      model :channel, :create_channel
      model :membership, :create_membership
    end

    step :auto_join_users_if_needed

    private

    # The category is looked up here only to scope the permission check, so an
    # unauthorized caller gets the same answer whether or not it exists.
    def can_create_channel(guardian:, params:)
      guardian.can_create_chat_channel?(Category.find_by(id: params.category_id))
    end

    def public_channels_enabled
      SiteSetting.enable_public_channels
    end

    def fetch_category(params:)
      Category.find_by(id: params.category_id)
    end

    def can_create_channel_in_category(guardian:, category:)
      guardian.can_manage_category_private_space?(category) ||
        guardian.can_post_in_category?(category)
    end

    # Auto-join and threading have bulk or site-wide effects, so they stay with staff.
    def delegated_create_is_ordinary(guardian:, params:)
      guardian.is_staff? || !(params.auto_join_users || params.threading_enabled)
    end

    def category_channel_does_not_exist(category:, params:)
      !Chat::Channel.exists?(chatable: category, name: params.name)
    end

    def create_channel(category:, params:)
      category.create_chat_channel(
        user_count: 1,
        **params.slice(:name, :slug, :description, :auto_join_users, :threading_enabled, :emoji),
      )
    end

    def create_membership(channel:, guardian:)
      channel.user_chat_channel_memberships.create(user: guardian.user, following: true)
    end

    def auto_join_users_if_needed(channel:)
      Chat::AutoJoinChannels.call(params: { channel_id: channel.id }) if channel.auto_join_users?
    end
  end
end
