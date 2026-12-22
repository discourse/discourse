# frozen_string_literal: true

module Categories
  module Types
    class Base
      CONFIGURATION_SCHEMA_DEFINITION = {
        "type" => "object",
        "additionalProperties" => false,
        "properties" => {
          "general_category_settings" => {
            "type" => "object",
            "additionalProperties" => {
              "$ref" => "#/$defs/general_field_config",
            },
          },
          "site_settings" => {
            "type" => "object",
          },
          "category_custom_fields" => {
            "type" => "object",
            "additionalProperties" => {
              "$ref" => "#/$defs/field_config",
            },
          },
          "category_settings" => {
            "type" => "object",
            "additionalProperties" => {
              "$ref" => "#/$defs/field_config",
            },
          },
          "site_texts" => {
            "type" => "object",
            "additionalProperties" => {
              "$ref" => "#/$defs/site_text_field_config",
            },
          },
        },
        "$defs" => {
          "general_field_config" => {
            "type" => "object",
            "required" => %w[default type],
            "additionalProperties" => false,
            "properties" => {
              "default" => true,
              "type" => {
                "type" => "string",
                "minLength" => 1,
              },
              "required" => {
                "type" => "boolean",
              },
              "show_on_create" => {
                "type" => "boolean",
              },
              "show_on_edit" => {
                "type" => "boolean",
              },
            },
          },
          "field_config" => {
            "type" => "object",
            "required" => %w[default type label],
            "additionalProperties" => false,
            "properties" => {
              "default" => true,
              "type" => {
                "type" => "string",
                "minLength" => 1,
              },
              "subtype" => {
                "type" => "string",
                "minLength" => 1,
              },
              "label" => {
                "type" => "string",
                "minLength" => 1,
              },
              "description" => {
                "type" => "string",
              },
              "choices" => {
                "type" => "array",
              },
              "required" => {
                "type" => "boolean",
              },
              "depends_on" => {
                "type" => "string",
                "minLength" => 1,
              },
              "show_on_create" => {
                "type" => "boolean",
              },
              "show_on_edit" => {
                "type" => "boolean",
              },
            },
          },
          "site_text_field_config" => {
            "type" => "object",
            "required" => %w[label],
            "additionalProperties" => false,
            "properties" => {
              "label" => {
                "type" => "string",
                "minLength" => 1,
              },
              "description" => {
                "type" => "string",
              },
              "depends_on" => {
                "type" => "string",
                "minLength" => 1,
              },
            },
          },
        },
      }.freeze

      class << self
        # Every category type must have a unique type_id.
        def type_id(id = nil)
          if id
            @type_id = id.to_sym
          else
            @type_id || name.demodulize.underscore.to_sym
          end
        end

        # Returns true if the category provided is of this type,
        # based on settings, category attributes, etc.
        #
        # This MUST be overridden by category types.
        def category_matches?(category)
          raise NotImplementedError
        end

        # Returns a relation for categories that match this type (for counting, listing, etc.).
        # Override in subclasses that match a subset of categories (e.g. by custom_fields).
        #
        # Basically the same as category_matches but for a list instead.
        #
        # See Categories::TypeRegistry.counts for an example of how this is used.
        def find_matches
          raise NotImplementedError
        end

        # Use this to enable any related plugin for the category type,
        # since we register category types without the plugin being enabled.
        #
        # This SHOULD be overridden by category types if they are related to a plugin.
        def enable_plugin
        end

        # Returns true if this type overrides enable_plugin with actual behavior.
        # Used to determine if admin privileges are required to configure this type.
        def enables_plugin?
          method(:enable_plugin).owner != Categories::Types::Base.singleton_class
        end

        # Returns true if the plugin required by this category type is already enabled.
        # This MUST be overridden by category types that define enable_plugin.
        def plugin_enabled?
          raise NotImplementedError if enables_plugin?
          true
        end

        # Configure any category-specific settings or custom fields that are
        # specific to this category type, including whatever setting or custom
        # field values make this category type unique.
        #
        # This SHOULD be overridden by category types.
        def configure_category(category, guardian:, configuration_values: {})
          raise NotImplementedError
        end

        # Reverse whatever configure_category does to mark this category as
        # a specific type. E.g. if there is a custom field that is set to true,
        # unconfigure_category should set it to false.
        #
        # This SHOULD be overridden by category types.
        def unconfigure_category(category, guardian:)
          raise NotImplementedError
        end

        # Returns the current per-category +category_settings+ values for
        # the given category. Used by the serializer to preload the edit
        # form with stored values instead of schema defaults.
        #
        # This SHOULD be overridden by category types that declare
        # +category_settings+.
        def read_category_settings(category)
          {}
        end

        # Returns a hash describing the configuration schema for this category type.
        # This schema drives both the UI (what settings are shown to admins in the
        # category creator) and the site-setting update allowlist.
        #
        # The hash MAY include any subset of the following top-level keys.
        # All top-level keys are optional; an empty hash is valid.
        #
        #   {
        #     general_category_settings: {
        #       # Used to prefill basic category fields when creating a new category.
        #       # Each key is the category field name (Symbol).
        #       # Each value is a config Hash:
        #       #   default:     (required) Any value; the field's default when creating a new category.
        #       #   type:        (required) Symbol — e.g. :integer, :string, :boolean, matching site setting types.
        #       name: {
        #         value: "My Category",
        #         type: :string,
        #       },
        #       style_type: {
        #         value: "emoji",
        #         type: :string,
        #       },
        #       emoji: {
        #         value: "🔥",
        #         type: :string,
        #       },
        #     },
        #
        #     site_settings: {
        #       # Each key must be a valid SiteSetting name.
        #       # The value is the desired default to apply when this category type is configured.
        #       show_filter_by_solved_status: true,
        #     },
        #
        #     category_custom_fields: {
        #       # Each key is the custom field name (Symbol).
        #       # Each value is a config Hash:
        #       #   default:     (required) Any value; the field's default.
        #       #   type:        (required) Symbol — e.g. :integer, :string, :boolean, matching site setting types.
        #       #   label:       (required) String — FormKit label shown in UI
        #       #   description: (optional) String — FormKit description/help text shown in UI
        #       #   show_on_create: (optional) Boolean — Whether to show the field on category creation. Defaults to true.
        #       #   show_on_edit: (optional) Boolean — Whether to show the field on category edit. Defaults to true.
        #       solved_topics_auto_close_hours: {
        #         default: 48,
        #         type: :integer,
        #         label: "Auto-close after solved (hours)",
        #         description: "Close topics this many hours after being solved.",
        #       },
        #     },
        #
        #     category_settings: {
        #       # Same structure as category_custom_fields above.
        #     },
        #
        #     site_texts: {
        #       # Fields backed by a translation override (site text), not stored
        #       # on the category. Each key is the i18n key to edit. The value is
        #       # a config Hash:
        #       #   label:       (required) String — FormKit label shown in UI.
        #       #   description: (optional) String — FormKit help text.
        #       #   depends_on:  (optional) String — only show when this sibling
        #       #                custom field / setting is truthy.
        #       "js.solved.shared_issue.label" => {
        #         label: "Shared issue label",
        #       },
        #     },
        #   }
        #
        # Use +validate_schema!+ to verify a schema conforms to this contract.
        def configuration_schema
          {}
        end

        # Convenience method to get the setting/custom field names (keys)
        # for a given schema type.
        #
        # Valid values for the +schema_type+ parameter are:
        # - :general_category_settings
        # - :site_settings
        # - :category_custom_fields
        # - :category_settings
        def configuration_schema_keys(schema_type)
          (configuration_schema[schema_type]&.keys || []).map(&:to_sym)
        end

        # Validates the hash returned by +configuration_schema+ using JSONSchemer.
        # Raises +ArgumentError+ with a descriptive message if invalid.
        # Also validates that any site_settings keys are real SiteSettings (a
        # runtime check that cannot be expressed in JSON Schema).
        def validate_schema!
          require "json_schemer" if !defined?(JSONSchemer)

          # Normalize Ruby symbol keys/values to strings via JSON round-trip
          schema_as_json = JSON.parse(configuration_schema.to_json)

          schemer = JSONSchemer.schema(CONFIGURATION_SCHEMA_DEFINITION)
          errors = schemer.validate(schema_as_json).to_a
          if errors.any?
            messages = errors.map { |err| JSONSchemer::Errors.pretty(err) }.join("; ")
            raise ArgumentError, "#{name}#configuration_schema is invalid: #{messages}"
          end

          # Validate site_settings keys are real SiteSettings (runtime check)
          schema_as_json["site_settings"]&.each_key do |setting_name|
            unless SiteSetting.has_setting?(setting_name)
              raise ArgumentError,
                    "#{name}#configuration_schema[:site_settings] references unknown SiteSetting: #{setting_name.inspect}"
            end
          end
        end

        # Used as an extension point to limit access to a category type
        # based on certain conditions, mostly for Discourse hosting.
        def available?
          true
        end

        # Checks availability considering both the base available? check and
        # guardian permissions. Types that enable plugins require admin access
        # only when the plugin is not already enabled.
        def available_for?(guardian = nil)
          return false if enables_plugin? && !plugin_enabled? && guardian && !guardian.is_admin?
          available?
        end

        # One level above available? to allow for more granular control over visibility.
        # For example, a category type may not be visible at all if a plugin isn't installed
        # or if a certain site setting is not enabled, whereas available? is more
        # for gating access on other conditions, and will still show the category type
        # in the UI.
        def visible?
          true
        end

        # Also used as an extension point to add additional keys/values to
        # the hashes returned by +summary+ and +metadata+, mostly for Discourse hosting.
        def additional_metadata
          {}
        end

        def icon
          "memo"
        end

        # Sprite icon for the type chooser, preferred over the +icon+ emoji when
        # present. Use base names (not +far-+/+fab-+) so the site's icon set and
        # theme replacements apply; it must be in the sprite (+register_svg_icon+).
        def svg_icon
          nil
        end

        # Configure any custom fields that are specific to this category type,
        # should be called from within +configure_category+ for each type.
        #
        # This SHOULD NOT be overridden by category types.
        def configure_custom_fields(category, guardian:, configuration_values: {})
          if configuration_values.is_a?(Hash)
            configuration_values = configuration_values.symbolize_keys
          end
          configuration_schema[:category_custom_fields]&.each do |field_name, config|
            value = configuration_values.fetch(field_name.to_sym, config[:default])
            category.custom_fields[field_name.to_s] = value.to_s
          end

          category.save_custom_fields
        end

        # Configure any site settings that are specific to this category type.
        # The configuration schema must be defined for this, as it is also used
        # to show related settings in the UI for the category creator based
        # on type.
        #
        # This SHOULD NOT be overridden by category types.
        def configure_site_settings(category, guardian:, configuration_values: {})
          if configuration_values.is_a?(Hash)
            configuration_values = configuration_values.symbolize_keys
          end
          category_type_settings =
            configuration_schema[:site_settings]&.map do |setting_name, config|
              default_value = config.is_a?(Hash) ? config[:default] : config
              {
                setting_name: setting_name.to_s,
                value: configuration_values.fetch(setting_name.to_sym, default_value),
              }
            end

          return if category_type_settings.blank?

          # We do this because we want to allow updating hidden settings for the
          # category type, but not other settings. The configuration schema for
          # a category type defines which settings it wants to change, so that's
          # a good source to use as an allowlist here.
          allowed_setting_names = category.category_type_site_setting_names
          SiteSetting::Update.call(
            guardian:,
            options: {
              allow_changing_hidden: allowed_setting_names,
            },
            params: {
              settings: category_type_settings,
            },
          )
        end

        # Describes the type without its configuration schema, which is expensive
        # to resolve and only needed when creating or editing a category.
        def summary(guardian: nil)
          name = I18n.t("category_types.#{type_id}.name", default: type_id.to_s.titleize)
          result = {
            id: type_id,
            name: name,
            title: I18n.t("category_types.#{type_id}.title", default: name),
            description: I18n.t("category_types.#{type_id}.description", default: ""),
            icon:,
            svg_icon:,
            available: available?,
            visible: visible?,
          }
          if enables_plugin?
            result[:required_plugin] = Categories::TypeRegistry.plugin_display_name(type_id)
            result[:can_enable_plugin] = available_for?(guardian)
            if !result[:can_enable_plugin]
              result[:contact_admin_username] = most_recently_active_admin&.username
            end
          end
          result.merge(additional_metadata)
        end

        # Used when serializing the category configuration schema to the client.
        def metadata(guardian: nil, overridden_site_settings: nil)
          summary(guardian:).merge(
            configuration_schema: resolved_configuration_schema(overridden_site_settings:),
          )
        end

        def most_recently_active_admin
          User.active_admins.order(last_seen_at: :desc).first
        end

        private

        def resolved_configuration_schema(overridden_site_settings: nil)
          schema = configuration_schema
          return {} if schema.blank?
          overridden_site_settings ||=
            if schema[:site_settings].present?
              SiteSetting
                .provider
                .all
                .each_with_object({}) { |setting, result| result[setting.name.to_sym] = true }
            else
              {}
            end

          entries = {
            general_category_settings: [],
            site_settings: [],
            category_settings: [],
            category_custom_fields: [],
            site_texts: [],
          }

          schema[:general_category_settings]&.each do |setting_name, config|
            entries[:general_category_settings] << {
              key: setting_name.to_s,
              default: config[:default],
              type: config[:type].to_s,
              required: config[:required],
              show_on_create: config[:show_on_create].nil? ? true : config[:show_on_create],
              show_on_edit: config[:show_on_edit].nil? ? true : config[:show_on_edit],
            }
          end

          schema[:site_settings]&.each do |setting_name, target_value|
            config = target_value.is_a?(Hash) ? target_value : { default: target_value }

            meta = SiteSetting.setting_metadata_hash(setting_name)
            depends_on = SiteSetting.type_supervisor.dependencies[setting_name.to_sym]&.first&.to_s
            entry = {
              key: setting_name.to_s,
              default: config[:default],
              current: SiteSetting.public_send(setting_name),
              overridden: overridden_site_settings.key?(setting_name.to_sym),
              type: config[:type] || meta[:type],
              label: config[:label] || meta[:humanized_name],
              choices: config[:choices] || meta[:choices],
              description: meta[:description],
              required: config[:required],
              show_on_create: true,
              show_on_edit: true,
            }
            entry[:depends_on] = depends_on if depends_on
            entry[:min] = meta[:min] if meta[:min]
            entry[:max] = meta[:max] if meta[:max]
            entries[:site_settings] << entry
          end

          schema[:category_settings]&.each do |field_name, config|
            entries[:category_settings] << {
              key: field_name.to_s,
              default: config[:default],
              type: config[:type].to_s,
              label: config[:label],
              subtype: config[:subtype]&.to_s,
              choices: config[:choices],
              description: config[:description],
              required: config[:required],
              show_on_create: config[:show_on_create].nil? ? true : config[:show_on_create],
              show_on_edit: config[:show_on_edit].nil? ? true : config[:show_on_edit],
            }
          end

          schema[:category_custom_fields]&.each do |field_name, config|
            entry = {
              key: field_name.to_s,
              default: config[:default],
              type: config[:type].to_s,
              subtype: config[:subtype]&.to_s,
              label: config[:label],
              description: config[:description],
              choices: config[:choices],
              required: config[:required],
              show_on_create: config[:show_on_create].nil? ? true : config[:show_on_create],
              show_on_edit: config[:show_on_edit].nil? ? true : config[:show_on_edit],
            }
            entry[:depends_on] = config[:depends_on].to_s if config[:depends_on]
            entries[:category_custom_fields] << entry
          end

          schema[:site_texts]&.each do |text_key, config|
            entry = {
              key: text_key.to_s,
              # FormKit parses "." and "-" in field names as nested paths, so the
              # form binds to this separator-free +name+ (already namespaced by
              # the parent site_texts object) while +key+ stays the i18n key used
              # by the site_texts API.
              name: text_key.to_s.gsub(/\W/, "_"),
              label: config[:label],
              description: config[:description],
              current: I18n.with_locale(SiteSetting.default_locale) { I18n.t(text_key) },
              show_on_create: true,
              show_on_edit: true,
            }
            entry[:depends_on] = config[:depends_on].to_s if config[:depends_on]
            entries[:site_texts] << entry
          end

          entries
        end
      end
    end
  end
end
