# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UploadFile < RequesterOwnedWriteTool
        def self.name
          "discourse_upload_file"
        end

        def self.translation_key
          "upload_file"
        end

        def self.signature
          signature_with_schema(
            description:
              "Upload a file on behalf of the requester from supplied base64 data or a public HTTP(S) URL.",
            parameters: [
              {
                name: "upload_type",
                description: "Upload use",
                type: "string",
                enum: UploadCreator::REQUESTER_UPLOAD_TYPES,
                required: true,
              },
              { name: "image_data", description: "Raw base64 file data", type: "string" },
              {
                name: "filename",
                description: "Name of a file supplied as base64",
                type: "string",
              },
              { name: "url", description: "Public HTTP or HTTPS file URL", type: "string" },
            ],
          )
        end

        def invoke
          guardian = requester_guardian!
          values = parameters.compact
          unless values.values.all? { |value| value.is_a?(String) } &&
                   values[:url].to_s.length <= 2_048 && values[:filename].to_s.length <= 255
            raise Discourse::InvalidParameters
          end

          upload =
            UploadCreator.create_for_requester!(
              guardian:,
              type: values[:upload_type],
              image_data: values[:image_data],
              filename: values[:filename],
              url: values[:url],
            )
          UploadSerializer
            .new(upload, root: false)
            .as_json
            .deep_symbolize_keys
            .slice(
              :id,
              :url,
              :short_url,
              :short_path,
              :original_filename,
              :extension,
              :filesize,
              :width,
              :height,
              :human_filesize,
            )
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue UploadCreator::RequesterUploadError => error
          error_response(error.code ? I18n.t("mcp.errors.#{error.code}") : error.message)
        rescue RateLimiter::LimitExceeded => error
          error_response(error.message)
        rescue Discourse::InvalidParameters
          error_response(I18n.t("mcp.errors.invalid_upload_source"))
        end
      end
    end
  end
end
