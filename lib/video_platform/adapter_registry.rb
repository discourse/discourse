# frozen_string_literal: true

module VideoPlatform
  class AdapterRegistry
    BUILT_IN_ADAPTERS = {
      "aws_mediaconvert" => "VideoPlatform::Adapters::AwsMediaconvertAdapter",
      "remote_transcoder" => "VideoPlatform::Adapters::RemoteTranscoderAdapter",
      "cloudflare_stream" => "VideoPlatform::Adapters::CloudflareStreamAdapter",
      "mux" => "VideoPlatform::Adapters::MuxAdapter",
      "bunny_stream" => "VideoPlatform::Adapters::BunnyStreamAdapter",
    }.freeze

    def self.all
      adapters = {}
      BUILT_IN_ADAPTERS.each { |name, klass_name| adapters[name] = klass_name.constantize }
      DiscoursePluginRegistry.video_provider_adapters.each do |name, klass_or_name|
        adapters[name.to_s] = (
          if klass_or_name.is_a?(String)
            klass_or_name.constantize
          else
            klass_or_name
          end
        )
      end
      adapters
    end

    def self.adapter_names
      all.keys
    end

    def self.fetch(name)
      klass = all[name.to_s]
      if klass.nil?
        raise Discourse::InvalidParameters.new("Unknown video provider adapter: #{name}")
      end
      klass
    end

    def self.valid_adapter?(name)
      all.key?(name.to_s)
    end

    def self.metadata_list
      all.map do |name, klass|
        {
          name: name,
          storage_mode: klass.storage_mode.to_s,
          capabilities: klass.capabilities,
          config_schema: klass.config_schema,
          credential_fields: klass.credential_fields,
        }
      end
    end
  end
end
