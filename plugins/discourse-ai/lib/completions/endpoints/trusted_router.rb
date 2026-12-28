# frozen_string_literal: true

module DiscourseAi
  module Completions
    module Endpoints
      class TrustedRouter < OpenRouter
        def self.can_contact?(llm_model)
          llm_model.provider == "trusted_router"
        end

        def provider_id
          AiApiAuditLog::Provider::TrustedRouter
        end

        def prepare_payload(prompt, model_params, dialect)
          payload = super

          # A model switched over from OpenRouter can still carry its routing params.
          payload.delete(:provider)
          payload[:stream_options] = { include_usage: true } if @streaming_mode

          payload
        end
      end
    end
  end
end
