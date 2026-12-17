# frozen_string_literal: true

class Admin::Config::VideoProvidersController < Admin::AdminController
  def index
    providers = VideoProvider.includes(:video_credit_allocation).order(:id).to_a
    assets_counts = VideoAsset.active.group(:video_provider_id).count

    render json: {
             video_providers:
               ActiveModel::ArraySerializer.new(
                 providers,
                 each_serializer: VideoProviderSerializer,
                 scope: guardian,
                 assets_counts: assets_counts,
               ).as_json,
             adapters: VideoPlatform::AdapterRegistry.metadata_list,
             stats: {
               total_assets: VideoAsset.active.count,
               ready_assets: VideoAsset.state_ready.count,
               processing_assets: VideoAsset.in_progress.count,
               failed_assets: VideoAsset.state_failed.count,
               total_output_bytes: VideoAsset.active.sum(:total_output_bytes).to_i,
             },
           }
  end

  def show
    provider = VideoProvider.includes(:video_credit_allocation).find(params[:id])
    render json: {
             video_provider:
               VideoProviderSerializer.new(provider, scope: guardian, root: false).as_json,
             adapters: VideoPlatform::AdapterRegistry.metadata_list,
           }
  end

  def create
    save_provider(VideoProvider.new, log_action: "create_video_provider", status: :created)
  end

  def update
    save_provider(VideoProvider.find(params[:id]), log_action: "update_video_provider", status: :ok)
  end

  def destroy
    provider = VideoProvider.find(params[:id])
    if provider.seeded?
      return(
        render_json_error(
          I18n.t("video_platform.errors.cannot_delete_seeded_provider"),
          status: 422,
        )
      )
    end

    if provider.video_assets.exists?
      return(
        render_json_error(
          I18n.t("video_platform.errors.cannot_delete_provider_with_videos"),
          status: 422,
        )
      )
    end

    if provider.cleanup_pending?
      return(
        render_json_error(
          I18n.t("video_platform.errors.cannot_delete_provider_during_cleanup"),
          status: 422,
        )
      )
    end

    if provider.destroy
      StaffActionLogger.new(current_user).log_custom(
        "delete_video_provider",
        provider_id: provider.id,
        name: provider.name,
      )
      render json: success_json
    else
      render_json_error(provider)
    end
  end

  def test
    provider = VideoProvider.find(params[:id])
    result = provider.adapter_instance.test_connection
    render json: result, status: result[:ok] ? :ok : :unprocessable_entity
  end

  def set_default
    provider = VideoProvider.find(params[:id])
    provider.set_as_default!
    StaffActionLogger.new(current_user).log_custom(
      "set_default_video_provider",
      provider_id: provider.id,
      name: provider.name,
    )
    render json: {
             video_provider:
               VideoProviderSerializer.new(provider.reload, scope: guardian, root: false).as_json,
           }
  end

  def migrate
    source = VideoProvider.find(params[:id])
    target = VideoProvider.find(params.require(:target_provider_id))

    if source.id == target.id
      return render_json_error(I18n.t("video_platform.errors.same_migration_provider"), status: 422)
    end

    Jobs.enqueue(
      :migrate_video_provider,
      source_provider_id: source.id,
      target_provider_id: target.id,
      batch_size:
        params[:batch_size].presence&.to_i || Jobs::MigrateVideoProvider::DEFAULT_BATCH_SIZE,
    )

    StaffActionLogger.new(current_user).log_custom(
      "migrate_video_provider",
      source_provider_id: source.id,
      target_provider_id: target.id,
    )

    render json: success_json
  end

  private

  def save_provider(provider, log_action:, status:)
    attrs = provider_params
    attrs = attrs.except(:adapter) if provider.seeded?
    provider.assign_attributes(attrs)

    if VideoPlatform::AdapterRegistry.valid_adapter?(provider.adapter)
      assign_adapter_settings(provider)

      missing = provider.seeded? ? [] : provider.missing_required_settings
      if missing.present?
        return(
          render_json_error(
            I18n.t("video_platform.errors.missing_provider_settings", settings: missing.join(", ")),
            status: 422,
          )
        )
      end
    end

    VideoProvider.transaction do
      return render_json_error(provider) if !provider.save

      upsert_credit_allocation!(provider)
    end
    StaffActionLogger.new(current_user).log_custom(
      log_action,
      provider_id: provider.id,
      name: provider.name,
      adapter: provider.adapter,
    )
    render json: {
             video_provider:
               VideoProviderSerializer.new(provider.reload, scope: guardian, root: false).as_json,
           },
           status: status
  rescue ActiveRecord::RecordInvalid => e
    render_json_error(e.record)
  end

  def assign_adapter_settings(provider)
    adapter_class = provider.adapter_class
    switched_adapter = provider.persisted? && provider.adapter_changed?
    provider.credentials = {} if switched_adapter

    if (submitted = config_param)
      schema_keys = adapter_class.config_schema.map { |field| field[:key] }
      # Keys outside the schema are set by the hosting, not by this form.
      unmanaged = switched_adapter ? {} : provider.config.except(*schema_keys)
      provider.config = unmanaged.merge(adapter_class.normalize_config(submitted))
    end

    provider.merge_credentials!(credentials_param) if !provider.seeded?
  end

  def provider_params
    params.require(:video_provider).permit(
      :name,
      :adapter,
      :enabled,
      :is_default,
      :source_retention_policy,
      :source_retention_days,
      :backup_to_store,
    )
  end

  def config_param
    raw = params.dig(:video_provider, :config)
    raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : nil
  end

  def credentials_param
    raw = params.dig(:video_provider, :credentials)
    raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : nil
  end

  def upsert_credit_allocation!(provider)
    alloc_params = params.dig(:video_provider, :credit_allocation)
    return if alloc_params.blank?

    allocation = provider.video_credit_allocation || provider.build_video_credit_allocation
    allocation.monthly_encoded_minutes =
      alloc_params[:monthly_encoded_minutes].to_i if alloc_params.key?(:monthly_encoded_minutes)
    allocation.soft_limit_percentage =
      alloc_params[:soft_limit_percentage].to_i if alloc_params.key?(:soft_limit_percentage)
    # No allowance means unlimited, which is also what a missing row means.
    return if allocation.new_record? && allocation.monthly_encoded_minutes.to_i == 0

    allocation.save!
  end
end
