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
    provider = VideoProvider.new(provider_params)
    provider.credentials = credentials_param if credentials_param.present?

    if provider.save
      upsert_credit_allocation!(provider)
      StaffActionLogger.new(current_user).log_custom(
        "create_video_provider",
        provider_id: provider.id,
        name: provider.name,
        adapter: provider.adapter,
      )
      render json: {
               video_provider:
                 VideoProviderSerializer.new(provider.reload, scope: guardian, root: false).as_json,
             },
             status: :created
    else
      render_json_error(provider)
    end
  end

  def update
    provider = VideoProvider.find(params[:id])
    attrs = provider_params
    attrs = attrs.except(:adapter) if provider.seeded?

    provider.assign_attributes(attrs)
    if credentials_param.present? && !provider.seeded?
      provider.merge_credentials!(credentials_param)
    end

    if provider.save
      upsert_credit_allocation!(provider)
      StaffActionLogger.new(current_user).log_custom(
        "update_video_provider",
        provider_id: provider.id,
        name: provider.name,
      )
      render json: {
               video_provider:
                 VideoProviderSerializer.new(provider.reload, scope: guardian, root: false).as_json,
             }
    else
      render_json_error(provider)
    end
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

  def provider_params
    raw = params.require(:video_provider)
    permitted =
      raw.permit(
        :name,
        :adapter,
        :enabled,
        :is_default,
        :source_retention_policy,
        :source_retention_days,
        :backup_to_store,
      )
    if raw[:config].present?
      config_hash = raw[:config].respond_to?(:to_unsafe_h) ? raw[:config].to_unsafe_h : raw[:config]
      permitted[:config] = config_hash.deep_stringify_keys if config_hash.is_a?(Hash)
    end
    permitted
  end

  def credentials_param
    raw = params.dig(:video_provider, :credentials)
    return nil if raw.blank?
    raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw
  end

  def upsert_credit_allocation!(provider)
    alloc_params = params.dig(:video_provider, :credit_allocation)
    return if alloc_params.blank?

    allocation = provider.video_credit_allocation || provider.build_video_credit_allocation
    allocation.monthly_encoded_minutes =
      alloc_params[:monthly_encoded_minutes].to_i if alloc_params.key?(:monthly_encoded_minutes)
    allocation.soft_limit_percentage =
      alloc_params[:soft_limit_percentage].to_i if alloc_params.key?(:soft_limit_percentage)
    allocation.save!
  end
end
