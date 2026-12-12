# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetTheme < SiteAdministrationReadTool
        MAX_CODE_PAGE_BYTES = 64.kilobytes

        def self.name
          "discourse_get_theme"
        end

        def self.translation_key
          "get_theme"
        end

        def self.signature
          schema = DiscourseMcp::Tools::GetTheme::INPUT_SCHEMA
          signature_from_schema(
            description: "Read a theme, its current code revision, and one page of fields.",
            input_schema:
              schema.merge(
                properties:
                  schema.fetch(:properties).merge(
                    field_limit: {
                      type: "integer",
                      minimum: 1,
                      maximum: 100,
                      default: 20,
                    },
                    field_offset: {
                      type: "integer",
                      minimum: 0,
                      maximum: 100_000,
                    },
                    include_code: {
                      type: "boolean",
                      description: "Set to false to return field metadata only.",
                    },
                  ),
              ),
          )
        end

        def self.accepted_options
          super + [option(:include_theme_code, type: :boolean)]
        end

        def invoke
          read_as_admin do |guardian, args|
            theme = ThemeAdministration.get!(guardian, args.fetch("theme_id"), preload: false)
            offset = args.fetch("field_offset", 0)
            limit = args.fetch("field_limit", 20)
            include_code = options[:include_theme_code] && args.fetch("include_code", true)
            fields =
              theme
                .theme_fields
                .select(:id, :name, :target_id, :type_id, :upload_id)
                .includes(:upload)
                .order(:id)
                .offset(offset)
                .limit(limit + 1)
                .to_a
            page = fields.first(limit)
            values = include_code ? bounded_field_values(theme, page) : {}
            code_omitted = include_code && values.size != page.size
            {
              theme: {
                id: theme.id,
                name: theme.name,
                component: theme.component?,
                enabled: theme.enabled?,
                default: theme.default?,
                code_revision: ThemeAdministration.code_revision(theme),
                applies_to_default_theme: ThemeAdministration.applies_to_default_theme?(theme),
                parent_theme_ids: theme.parent_theme_ids,
                child_theme_ids: theme.child_theme_ids,
                next_field_offset: (offset + limit if fields.size > limit),
                **(code_omitted ? { code_omitted: true } : {}),
                fields:
                  page.map do |field|
                    metadata = {
                      name: field.name,
                      target: Theme.lookup_target(field.target_id),
                      file_path: field.file_path,
                      upload_id: field.upload_id,
                    }
                    metadata[:value] = values[field.id] if include_code && !code_omitted
                    metadata
                  end,
              },
            }
          end
        rescue ThemeAdministration::Failure => error
          return error_response(error.message) if error.code.nil?

          key = error.code.is_a?(String) ? error.code : "mcp.errors.#{error.code}"
          error_response(I18n.t(key, **error.details))
        end

        private

        def bounded_field_values(theme, page)
          selected =
            theme
              .theme_fields
              .where(id: page.map(&:id))
              .select(
                :id,
                :value,
                "COALESCE(SUM(OCTET_LENGTH(value)) OVER (), 0) AS page_code_bytes",
              )
          ThemeField
            .from(selected, :theme_fields)
            .where("page_code_bytes <= ?", MAX_CODE_PAGE_BYTES)
            .pluck(:id, :value)
            .to_h
        end
      end
    end
  end
end
