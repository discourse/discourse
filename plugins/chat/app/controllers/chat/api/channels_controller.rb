# frozen_string_literal: true

class Chat::Api::ChannelsController < Chat::ApiController
  CHANNEL_EDITABLE_PARAMS = %i[name description slug threading_enabled emoji]
  CATEGORY_CHANNEL_EDITABLE_PARAMS = %i[auto_join_users allow_channel_wide_mentions]

  def index
    permitted =
      params.permit(
        :filter,
        :limit,
        :offset,
        :status,
        :chatable_id,
        :chatable_type,
        :include_subcategories,
      )

    options = { filter: permitted[:filter], limit: (permitted[:limit] || 25).to_i }
    options[:offset] = permitted[:offset].to_i
    options[:status] = Chat::Channel.statuses[permitted[:status]] ? permitted[:status] : nil
    options[:chatable_id] = permitted[:chatable_id]
    options[:chatable_type] = permitted[:chatable_type]

    if options[:chatable_type] == "Category"
      options[:include_subcategories] = ActiveModel::Type::Boolean.new.cast(
        permitted[:include_subcategories],
      )
    end

    memberships = current_user ? Chat::ChannelMembershipManager.all_for_user(current_user) : []
    channels = Chat::ChannelFetcher.secured_public_channels(guardian, options)
    shared_channel_serializer_options =
      DiscoursePluginRegistry.apply_modifier(:chat_channel_serializer_public_options, {}, guardian)
    serialized_channels =
      channels.map do |channel|
        Chat::ChannelSerializer.new(
          channel,
          scope: guardian,
          membership: memberships.find { |membership| membership.chat_channel_id == channel.id },
          **shared_channel_serializer_options,
        )
      end

    load_more_params = options.merge(offset: options[:offset] + options[:limit]).to_query
    load_more_url = URI::HTTP.build(path: "/chat/api/channels", query: load_more_params).request_uri

    render json: serialized_channels, root: "channels", meta: { load_more_url: load_more_url }
  end

  def destroy
    Chat::TrashChannel.call(service_params) do
      on_failed_policy(:invalid_access) { raise Discourse::InvalidAccess }
      on_model_not_found(:channel) { raise ActiveRecord::RecordNotFound }
      on_success { render(json: success_json) }
      on_failure { render(json: failed_json, status: :unprocessable_entity) }
      on_failed_contract do |contract|
        render(json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request)
      end
    end
  end

  def create
    channel_params =
      params.require(:channel).permit(
        :chatable_id,
        :name,
        :slug,
        :description,
        :auto_join_users,
        :threading_enabled,
        :emoji,
      )

    # NOTE: We don't allow creating channels for anything but category chatable types
    # at the moment. This may change in future, at which point we will need to pass in
    # a chatable_type param as well and switch to the correct service here.
    Chat::CreateCategoryChannel.call(
      service_params.merge(params: channel_params.merge(category_id: channel_params[:chatable_id])),
    ) do
      on_success do |channel:, membership:|
        render_serialized(channel, Chat::ChannelSerializer, root: "channel", membership:)
      end
      on_model_not_found(:category) { raise ActiveRecord::RecordNotFound }
      on_failed_policy(:can_create_channel) { raise Discourse::InvalidAccess }
      on_failed_policy(:public_channels_enabled) do
        render_json_error(I18n.t("chat.errors.public_channels_disabled"))
      end
      on_failed_policy(:can_create_channel_in_category) { raise Discourse::InvalidAccess }
      on_failed_policy(:delegated_create_is_ordinary) { raise Discourse::InvalidAccess }
      on_failed_policy(:category_channel_does_not_exist) do
        raise Discourse::InvalidParameters.new(I18n.t("chat.errors.channel_exists_for_category"))
      end
      on_model_errors(:channel) do |model|
        render_json_error(model, type: :record_invalid, status: 422)
      end
      on_model_errors(:membership) do |model|
        render_json_error(model, type: :record_invalid, status: 422)
      end
      on_failure { render(json: failed_json, status: :unprocessable_entity) }
      on_failed_contract do |contract|
        render(json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request)
      end
    end
  end

  def show
    channel = accessible_channel_from_params
    render_serialized(
      channel,
      Chat::ChannelSerializer,
      membership: current_user && channel.membership_for(current_user),
      root: "channel",
      include_extra_info: true,
    )
  end

  def update
    params_to_edit = editable_params(params, accessible_channel_from_params)
    params_to_edit.each { |k, v| params_to_edit[k] = nil if v.is_a?(String) && v.blank? }
    if ActiveRecord::Type::Boolean.new.deserialize(params_to_edit[:auto_join_users])
      auto_join_limiter(accessible_channel_from_params).performed!
    end

    Chat::UpdateChannel.call(service_params.deep_merge(params: params_to_edit.to_unsafe_h)) do
      on_success do |channel:|
        render_serialized(
          channel,
          Chat::ChannelSerializer,
          root: "channel",
          membership: channel.membership_for(current_user),
        )
      end
      on_model_not_found(:channel) { raise ActiveRecord::RecordNotFound }
      on_failed_policy(:check_channel_permission) { raise Discourse::InvalidAccess }
      on_failed_policy(:delegated_edit_is_ordinary) { raise Discourse::InvalidAccess }
    end
  end

  private

  def allow_anonymous_public_chat_access?
    action_name == "show" && anonymous_public_chat_access_enabled?
  end

  def channel_from_params
    @channel ||=
      find_channel_from_params { |channel| guardian.ensure_can_join_chat_channel!(channel) }
  end

  # Read/open/follow/edit endpoints; everything else keeps the join check.
  def accessible_channel_from_params
    @accessible_channel ||=
      find_channel_from_params do |channel|
        raise Discourse::InvalidAccess if !guardian.can_access_chat_channel?(channel)
      end
  end

  def find_channel_from_params
    channel = Chat::Channel.find(params.require(:channel_id))
    if allow_anonymous_public_chat_access?
      raise Discourse::NotFound if !guardian.can_preview_anonymous_public_chat_channel?(channel)
    else
      yield channel
    end
    channel
  end

  def membership_from_params
    @membership ||=
      begin
        membership =
          Chat::ChannelMembershipManager.new(channel_from_params).find_for_user(current_user)
        raise Discourse::NotFound if membership.blank?
        membership
      end
  end

  def auto_join_limiter(channel)
    RateLimiter.new(
      current_user,
      "auto_join_users_channel_#{channel.id}",
      1,
      3.minutes,
      apply_limit_to_staff: true,
    )
  end

  def editable_params(params, channel)
    permitted_params = CHANNEL_EDITABLE_PARAMS
    permitted_params += CATEGORY_CHANNEL_EDITABLE_PARAMS if channel.category_channel?
    params.require(:channel).permit(*permitted_params)
  end
end
