# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class UploadFile
      REQUIRED_SCOPES = [Scopes::CONTENT_WRITE].freeze
      UPLOAD_TYPES = %w[avatar profile_background card_background composer].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[upload_type],
          upload_type: SchemaDefinition.string(enum: UPLOAD_TYPES),
          image_data: SchemaDefinition.string(min_length: 1),
          url: SchemaDefinition.string(min_length: 1, max_length: 2_048),
          filename: SchemaDefinition.string(min_length: 1, max_length: 255),
          user_id: SchemaDefinition.integer(minimum: 1),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          optional: %w[short_url short_path extension width height filesize human_filesize],
          id: SchemaDefinition.integer,
          url: SchemaDefinition.string,
          short_url: SchemaDefinition.string,
          short_path: SchemaDefinition.string,
          original_filename: SchemaDefinition.string,
          extension: SchemaDefinition.string(nullable: true),
          width: SchemaDefinition.integer(nullable: true),
          height: SchemaDefinition.integer(nullable: true),
          filesize: SchemaDefinition.integer,
          human_filesize: SchemaDefinition.string,
        )

      def self.call(arguments:, request_context:)
        user = request_context.user or raise Discourse::InvalidAccess
        if arguments["user_id"].present? && arguments["user_id"] != user.id
          raise Discourse::InvalidAccess
        end
        upload =
          UploadCreator.create_for_requester!(
            guardian: request_context.guardian,
            type: arguments.fetch("upload_type"),
            image_data: arguments["image_data"],
            url: arguments["url"],
            filename: arguments["filename"],
          )

        serialized = UploadSerializer.new(upload, root: false).as_json.deep_symbolize_keys
        ToolHelpers.text_and_structured(
          serialized.slice(
            :id,
            :url,
            :short_url,
            :short_path,
            :original_filename,
            :extension,
            :width,
            :height,
            :filesize,
            :human_filesize,
          ),
        )
      rescue UploadCreator::RequesterUploadError => error
        raise ToolError, error.code ? I18n.t("mcp.errors.#{error.code}") : error.message
      end
    end
  end
end
