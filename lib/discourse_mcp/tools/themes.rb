# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module ThemeSupport
      ASSIGNABLE_FIELDS = %w[
        name
        color_scheme_id
        dark_color_scheme_id
        user_selectable
        enabled
        auto_update
      ].freeze
      # Mirrors Theme.targets / ThemeField.types; inlined so registration does not
      # depend on app autoloading during boot.
      TARGETS = %w[
        common
        desktop
        mobile
        settings
        translations
        extra_scss
        extra_js
        tests_js
        migrations
        about
      ].freeze
      FIELD_TYPES = %w[
        html
        scss
        theme_upload_var
        theme_color_var
        theme_var
        yaml
        js
        theme_screenshot_upload_var
        json
      ].freeze

      FIELD_INPUT_SCHEMA = {
        type: "object",
        properties: {
          name: {
            type: "string",
            minLength: 1,
            maxLength: 255,
          },
          target: {
            type: "string",
            enum: TARGETS,
          },
          value: {
            type: "string",
            maxLength: 1_000_000,
            description:
              "Inline source code or text for this field. Put CSS, SCSS, JavaScript, HTML, and YAML source here. An empty string removes an existing inline field.",
          },
          type: {
            type: "string",
            enum: FIELD_TYPES,
          },
          type_id: {
            type: "integer",
            minimum: 0,
            description:
              "Advanced numeric field type. Prefer type or allow inference from name and target.",
          },
          upload_id: {
            type: "integer",
            minimum: 1,
            description:
              "An existing upload ID returned by an upload tool. Only valid with type theme_upload_var or theme_screenshot_upload_var. Omit value when supplying upload_id. For inline source code, use value and omit upload_id.",
          },
        },
        required: %w[name target],
        additionalProperties: false,
      }.freeze

      module_function

      def ensure_admin!(guardian)
        guardian.ensure_is_admin!
      end

      def normalize_fields(fields)
        Array(fields).map do |field|
          normalized =
            field.slice("name", "target", "value", "type", "type_id", "upload_id").compact_blank
          normalized["value"] = field["value"] if field.key?("value")
          if normalized["type"].present? && !ThemeField.types.key?(normalized["type"].to_sym)
            raise ToolError, I18n.t("mcp.errors.theme_field_type_invalid", type: normalized["type"])
          end
          if field.key?("value") && !field["value"].is_a?(String)
            raise ToolError,
                  I18n.t("mcp.errors.theme_field_value_required", name: normalized["name"])
          end
          type_id =
            normalized["type_id"] ||
              (ThemeField.types[normalized["type"].to_sym] if normalized["type"].present?) ||
              ThemeField.guess_type(name: normalized["name"], target: normalized["target"])
          upload_field = [
            ThemeField.types[:theme_upload_var],
            ThemeField.types[:theme_screenshot_upload_var],
          ].include?(type_id)

          if normalized["upload_id"].present?
            if normalized["value"].present?
              raise ToolError, I18n.t("mcp.errors.theme_field_source_conflict")
            end
            unless upload_field
              raise ToolError,
                    I18n.t("mcp.errors.theme_inline_field_upload", name: normalized["name"])
            end
            unless Upload.exists?(id: normalized["upload_id"])
              raise ToolError, I18n.t("mcp.errors.theme_field_upload_not_found")
            end
          elsif !normalized.key?("value")
            raise ToolError,
                  I18n.t("mcp.errors.theme_field_value_required", name: normalized["name"])
          end

          if normalized["value"].present? && type_id && Theme.targets[normalized["target"]&.to_sym]
            candidate =
              ThemeField.new(
                name: normalized["name"],
                target_id: Theme.targets[normalized["target"].to_sym],
                type_id: type_id,
              )
            if [
                 ThemeField.types[:html],
                 ThemeField.types[:scss],
                 ThemeField.types[:js],
                 ThemeField.types[:yaml],
                 ThemeField.types[:json],
               ].include?(type_id) && candidate.file_path.nil?
              raise ToolError, I18n.t("mcp.errors.theme_field_location_invalid")
            end
          end

          normalized
        end
      end

      def theme_json(theme)
        {
          id: theme.id,
          name: theme.name,
          component: theme.component,
          enabled: theme.enabled,
          activation: {
            applies_to_default_theme: applies_to_default_theme?(theme),
            note:
              "Enabled does not mean applied. Components must be attached to a theme; standalone themes must be default or selected by a user. Browser appearance is not verified.",
          },
          user_selectable: theme.user_selectable,
          color_scheme_id: theme.color_scheme_id,
          dark_color_scheme_id: theme.dark_color_scheme_id,
          default: theme.default?,
          remote_theme_id: theme.remote_theme_id,
          child_theme_ids: theme.child_theme_ids,
          parent_theme_ids: theme.parent_theme_ids,
          created_at: theme.created_at.iso8601,
          updated_at: theme.updated_at.iso8601,
          theme_fields: theme.theme_fields.map { |field| theme_field_json(field) },
          code_revision: code_revision(theme),
          settings:
            theme.settings.values.map do |setting|
              ThemeSettingsSerializer.new(setting, root: false).as_json
            end,
          translations:
            theme.translations.map do |translation|
              { key: translation.key, value: translation.value, default: translation.default }
            end,
        }
      end

      def applies_to_default_theme?(theme)
        if theme.component?
          theme.enabled? && theme.parent_theme_ids.include?(SiteSetting.default_theme_id)
        else
          theme.default?
        end
      end

      # Ticks the admin's "Customize your site" onboarding step, but only for a
      # change visitors see.
      def record_site_customization(theme, user)
        return if !applies_to_default_theme?(theme)

        AdminOnboarding.complete_step("select_theme", user)
      end

      def theme_field_json(field)
        {
          name: field.name,
          target: ::Theme.lookup_target(field.target_id)&.to_s,
          type_id: field.type_id,
          value: field.value,
          upload_id: field.upload_id,
          error: field.error.presence,
          file_path: field.file_path,
        }
      end

      def code_revision(theme)
        Digest::SHA256.hexdigest(
          theme
            .theme_fields
            .reorder(:id)
            .pluck(:target_id, :name, :type_id, :value, :upload_id)
            .to_json,
        )
      end

      def raise_create_failure!(result)
        if result["result.policy.ensure_remote_themes_are_not_allowlisted"]&.failure?
          raise Discourse::InvalidAccess
        end

        contract = result["result.contract.default"]
        raise ToolError, contract.errors.full_messages.to_sentence if contract&.failure?

        model_failure = result["result.model.theme"]
        raise ToolError, model_failure.exception.message if model_failure&.exception

        theme = result[:theme]
        raise ToolError, theme.errors.full_messages.join(", ") if theme&.errors.present?

        raise ToolError, I18n.t("mcp.errors.theme_create_failed")
      end

      def ensure_fields_editable!(theme)
        raise Discourse::InvalidAccess if !::Theme.allowed_remote_theme_ids.nil?
        raise Discourse::InvalidAccess if theme.remote_theme&.is_git?
      end
    end

    class SetThemeCode
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[theme_id expected_code_revision],
          theme_id: SchemaDefinition::INTEGER,
          expected_code_revision: {
            type: "string",
            pattern: "^[0-9a-f]{64}$",
          },
          css: {
            type: "string",
            maxLength: 65_536,
          },
          javascript: {
            type: "string",
            maxLength: 65_536,
          },
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          theme: SchemaDefinition::OBJECT,
          verification: SchemaDefinition::OBJECT,
        )
      JAVASCRIPT_NAME = "discourse/api-initializers/mcp-theme-code.js"

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_is_admin!
        theme = Theme.find_by(id: arguments.fetch("theme_id"))
        raise ToolError, I18n.t("mcp.errors.theme_not_found") unless theme
        guardian.ensure_can_edit_theme!(theme)
        ThemeSupport.ensure_fields_editable!(theme)
        provided = %w[css javascript].select { |key| arguments.key?(key) }
        raise ToolError, I18n.t("mcp.errors.theme_code_required") if provided.empty?
        provided.each do |key|
          unless arguments[key].is_a?(String) && arguments[key].length <= 65_536
            raise ToolError, I18n.t("mcp.errors.theme_code_too_large")
          end
        end

        Theme.transaction do
          theme.lock!
          unless arguments["expected_code_revision"] == ThemeSupport.code_revision(theme)
            raise ToolError, I18n.t("mcp.errors.theme_code_stale")
          end
          fields = []
          if provided.include?("css")
            fields << { "target" => "common", "name" => "scss", "value" => arguments["css"] }
          end
          if provided.include?("javascript")
            fields << {
              "target" => "extra_js",
              "name" => JAVASCRIPT_NAME,
              "value" => arguments["javascript"],
            }
          end
          UpdateTheme.call(
            arguments: {
              "theme_id" => theme.id,
              "theme_fields" => fields,
            },
            request_context: request_context,
          )
          theme.reload
          if provided.include?("css") && arguments["css"].present?
            theme
              .theme_fields
              .find_by!(target_id: Theme.targets[:common], name: "scss")
              .compile_scss
          end
          if provided.include?("javascript") && (javascript = theme.load_all_extra_js).present?
            compiler = ThemeJavascriptCompiler.new(theme.id, theme.name, minify: false)
            compiler.append_tree(javascript)
            if error = compiler.error
              raise ToolError, I18n.t("mcp.errors.theme_code_js_invalid", message: error.message)
            end
          end
          ToolHelpers.text_and_structured(
            theme: ThemeSupport.theme_json(theme),
            verification: {
              saved: true,
              compilation_checked: true,
              browser_verified: false,
              note:
                "Saved and compilation checked; this does not verify selectors, imports in other files, or rendered browser behavior.",
            },
          )
        end
      rescue SassC::SyntaxError, SassC::NotRenderedError, AssetProcessor::TranspileError => error
        raise ToolError, I18n.t("mcp.errors.theme_code_compile_failed", message: error.message)
      end
    end

    class GetTheme
      REQUIRED_SCOPES = [Scopes::THEMES_READ].freeze
      INPUT_SCHEMA = SchemaDefinition.object(theme_id: SchemaDefinition::INTEGER)
      OUTPUT_SCHEMA = SchemaDefinition.object(theme: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        ThemeSupport.ensure_admin!(request_context.guardian)
        theme = ::Theme.include_relations.find_by(id: arguments.fetch("theme_id"))
        raise ToolError, I18n.t("mcp.errors.theme_not_found") if theme.blank?

        ToolHelpers.text_and_structured(theme: ThemeSupport.theme_json(theme))
      end
    end

    class CreateTheme
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[name],
          name: {
            type: "string",
            minLength: 1,
            maxLength: 100,
          },
          user_selectable: {
            type: "boolean",
            default: false,
          },
          color_scheme_id: {
            type: "integer",
            minimum: 1,
          },
          component: {
            type: "boolean",
            default: false,
          },
          default: {
            type: "boolean",
            default: false,
          },
          theme_fields: {
            type: "array",
            items: ThemeSupport::FIELD_INPUT_SCHEMA,
            maxItems: 100,
          },
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(theme: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_can_create_theme!

        result =
          Themes::Create.call(
            guardian:,
            params: {
              name: arguments.fetch("name"),
              user_id: request_context.user_id,
              user_selectable: arguments.fetch("user_selectable", false),
              color_scheme_id: arguments["color_scheme_id"],
              component: arguments.fetch("component", false),
              default: arguments.fetch("default", false),
              theme_fields: ThemeSupport.normalize_fields(arguments["theme_fields"]),
            },
          )

        ThemeSupport.raise_create_failure!(result) if result.failure?

        ThemeSupport.record_site_customization(result.theme, guardian.user)
        ToolHelpers.text_and_structured(theme: ThemeSupport.theme_json(result.theme))
      end
    end

    class UpdateTheme
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[theme_id],
          theme_id: SchemaDefinition::INTEGER,
          name: {
            type: "string",
            minLength: 1,
            maxLength: 100,
          },
          color_scheme_id: {
            type: "integer",
            minimum: 1,
          },
          dark_color_scheme_id: {
            type: "integer",
            minimum: 1,
          },
          user_selectable: SchemaDefinition::BOOLEAN,
          component: {
            type: "boolean",
            description:
              "Convert in place between theme and component. The default theme cannot be converted.",
          },
          enabled: SchemaDefinition::BOOLEAN,
          auto_update: SchemaDefinition::BOOLEAN,
          default: SchemaDefinition::BOOLEAN,
          theme_fields: {
            type: "array",
            items: ThemeSupport::FIELD_INPUT_SCHEMA,
            maxItems: 100,
          },
          child_theme_ids: {
            type: "array",
            items: {
              type: "integer",
              minimum: 1,
            },
            maxItems: 50,
          },
          parent_theme_ids: {
            type: "array",
            items: SchemaDefinition::INTEGER,
            maxItems: 50,
          },
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(theme: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        ThemeSupport.ensure_admin!(guardian)

        theme = ::Theme.include_relations.find_by(id: arguments.fetch("theme_id"))
        raise ToolError, I18n.t("mcp.errors.theme_not_found") if theme.blank?

        guardian.ensure_can_edit_theme!(theme)
        child_theme_ids = arguments["child_theme_ids"]
        parent_theme_ids = arguments["parent_theme_ids"]
        if arguments.key?("component") && arguments["component"] != theme.component?
          if arguments["component"]
            child_theme_ids = []
          else
            parent_theme_ids = []
          end
        end
        if !guardian.can_edit_theme_relations?(
             theme,
             child_theme_ids: child_theme_ids,
             parent_theme_ids: parent_theme_ids,
           )
          raise Discourse::InvalidAccess
        end

        ensure_system_theme_editable!(theme, arguments)
        if arguments.keys == ["theme_id"]
          raise ToolError, I18n.t("mcp.errors.theme_update_required")
        end

        if arguments["default"] && arguments.fetch("component", theme.component?)
          raise ToolError, I18n.t("themes.errors.component_no_default")
        end

        original_json = ThemeSerializer.new(theme, root: false).to_json
        ::Theme.transaction do
          if arguments.key?("component") && arguments["component"] != theme.component?
            raise ToolError, I18n.t("themes.errors.component_no_default") if theme.default?
            if arguments["component"]
              theme.switch_to_component!
            else
              theme.switch_to_theme!
            end
            theme.reload
            guardian.ensure_can_edit_theme!(theme)
          end
          assign_changes(theme, arguments)
          if !theme.save
            raise ToolError,
                  theme.errors.full_messages.join(", ").presence ||
                    I18n.t("mcp.errors.theme_update_failed")
          end

          apply_default(theme, arguments)
          theme = ::Theme.include_relations.find(theme.id)
          logger = StaffActionLogger.new(guardian.user)
          logger.log_theme_change(original_json, theme)
          if theme.component? && arguments.key?("enabled")
            if theme.enabled?
              logger.log_theme_component_enabled(theme)
            else
              logger.log_theme_component_disabled(theme)
            end
          end
          ThemeSupport.record_site_customization(theme, guardian.user)
        end

        ToolHelpers.text_and_structured(theme: ThemeSupport.theme_json(theme))
      rescue Discourse::InvalidParameters,
             ::Theme::InvalidFieldTargetError,
             ::Theme::InvalidFieldTypeError => error
        raise ToolError, error.message.presence || I18n.t("mcp.errors.theme_update_failed")
      end

      def self.ensure_system_theme_editable!(theme, arguments)
        return if !theme.system?

        requested = arguments.keys - %w[theme_id]
        raise Discourse::InvalidAccess if (requested - ::Theme::EDITABLE_SYSTEM_ATTRIBUTES).present?
      end
      private_class_method :ensure_system_theme_editable!

      def self.assign_changes(theme, arguments)
        ThemeSupport::ASSIGNABLE_FIELDS.each do |field|
          theme.public_send("#{field}=", arguments[field]) if arguments.key?(field)
        end

        if arguments.key?("child_theme_ids")
          ids = arguments["child_theme_ids"]
          if ids.present? &&
               (theme.component? || Theme.where(id: ids, component: true).count != ids.uniq.length)
            raise ToolError, I18n.t("mcp.errors.theme_children_must_be_components")
          end
          theme.child_theme_ids = ids
        end
        if arguments.key?("parent_theme_ids")
          ids = arguments["parent_theme_ids"]
          if ids.present? &&
               (
                 !theme.component? ||
                   Theme.where(id: ids, component: false).count != ids.uniq.length
               )
            raise ToolError, I18n.t("mcp.errors.theme_parents_must_be_themes")
          end
          theme.parent_theme_ids = ids
        end

        return if !arguments.key?("theme_fields")

        ThemeSupport.ensure_fields_editable!(theme)
        ThemeSupport
          .normalize_fields(arguments["theme_fields"])
          .each do |field|
            theme.set_field(
              target: field.fetch("target"),
              name: field.fetch("name"),
              value: field["value"],
              type: field["type"],
              type_id: field["type_id"],
              upload_id: field["upload_id"],
            )
          end
      end
      private_class_method :assign_changes

      def self.apply_default(theme, arguments)
        return if !arguments.key?("default")

        if arguments["default"]
          theme.set_default!
        elsif theme.default?
          ::Theme.clear_default!
        end
      end
      private_class_method :apply_default
    end
  end
end
