# frozen_string_literal: true

class VideoProviderSerializer < ApplicationSerializer
  attributes :id,
             :name,
             :adapter,
             :storage_mode,
             :enabled,
             :is_default,
             :seeded,
             :config,
             :configured_credential_keys,
             :source_retention_policy,
             :source_retention_days,
             :backup_to_store,
             :capabilities,
             :webhook_url,
             :assets_count,
             :credit_allocation,
             :created_at,
             :updated_at

  def seeded
    object.seeded?
  end

  def config
    # Seeded providers hide infrastructure internals if needed, custom providers return full non-secret config
    object.config || {}
  end

  def capabilities
    object.adapter_class.capabilities
  rescue Discourse::InvalidParameters
    {}
  end

  def webhook_url
    "#{Discourse.base_url}/videos/webhooks/#{object.id}"
  end

  def assets_count
    if @options[:assets_counts]
      @options[:assets_counts][object.id].to_i
    else
      object.video_assets.active.count
    end
  end

  def credit_allocation
    alloc = object.video_credit_allocation
    return nil if alloc.nil?
    {
      monthly_encoded_minutes: alloc.monthly_encoded_minutes,
      monthly_used_seconds: alloc.effective_used_seconds,
      remaining_seconds: alloc.remaining_seconds,
      usage_percentage: alloc.usage_percentage,
      soft_limit_percentage: alloc.soft_limit_percentage,
      soft_limit_reached: alloc.soft_limit_reached?,
    }
  end
end
