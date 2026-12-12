# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UploadThemeAsset < ThemeAdministrationTool
        def self.name
          "discourse_upload_theme_asset"
        end

        def self.translation_key
          "upload_theme_asset"
        end

        def self.signature
          signature_from_schema(
            description: "Upload an approved asset for a theme.",
            input_schema: DiscourseMcp::Tools::UploadThemeAsset::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_theme do |guardian, args|
            upload =
              ThemeAdministration.upload_asset!(
                guardian:,
                filename: args.fetch("filename"),
                file_data: args.fetch("file_data"),
              )
            { upload_id: upload.id, attached: false }
          end
        end
      end
    end
  end
end
