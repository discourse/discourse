# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UploadThemeAsset < ThemeWriteTool
        MCP_IDENTIFIER = "discourse_upload_theme_asset"

        def self.signature
          {
            name: name,
            description:
              "Uploads a base64-encoded file as a theme asset and returns its upload_id. Needs an administrator's approval. Administrators only.",
            json_schema: mcp_json_schema,
          }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.upload!(arguments, guardian:)
        end
      end
    end
  end
end
