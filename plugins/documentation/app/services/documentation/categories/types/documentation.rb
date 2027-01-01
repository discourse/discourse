# frozen_string_literal: true

module Documentation
  module Categories
    module Types
      class Documentation < ::Categories::Types::Base
        CUSTOM_FIELD = "doc_categories_documentation"
        # TODO: Backfill simple mode to true for Documentation categories without a value
        # when the documentation_simple_mode upcoming change becomes permanent.
        SIMPLE_MODE_FIELD = "doc_simple_mode"

        type_id :documentation

        class << self
          def enable_plugin
            return if activation_confirmed?

            with_activation_lock do
              SiteSetting.current_transaction.after_rollback { refresh_after_rollback }
              SiteSetting.documentation_enabled = true
            end
          end

          def plugin_enabled?
            SiteSetting.documentation_enabled
          end

          def visible?
            SiteSetting.documentation_index_editor && (plugin_enabled? || !globally_configured?)
          end

          alias_method :available?, :visible?

          def available_for?(guardian = nil)
            super && (!guardian || guardian.is_admin? || activation_confirmed?)
          end

          def category_matches?(category)
            visible? && plugin_enabled? && category.custom_fields[CUSTOM_FIELD] == true
          end

          def removed_from?(category)
            category.custom_fields[CUSTOM_FIELD] == false
          end

          def simple_mode_enabled?(category)
            return false unless SiteSetting.documentation_simple_mode && category

            fields = category.custom_fields
            is_documentation =
              if fields.key?(CUSTOM_FIELD)
                fields[CUSTOM_FIELD] == true
              else
                category.doc_index_topic_id.present?
              end

            is_documentation && fields[SIMPLE_MODE_FIELD] != false
          end

          def find_matches
            return ::Category.none if !visible? || !plugin_enabled?

            ::Category.where(
              id: ::CategoryCustomField.where(name: CUSTOM_FIELD, value: "t").select(:category_id),
            )
          end

          def configure_category(category, guardian:, configuration_values: {})
            category.with_lock do
              values = configuration_values || {}
              values = values.with_indifferent_access if values.is_a?(Hash)
              category_saved = false
              # Category edits echo the setup fields without the type's activation field.
              # Reapplying those defaults would turn a disabled sidebar back on.
              if !category_matches?(category) || values.empty? || values.key?(CUSTOM_FIELD)
                category.custom_fields[CUSTOM_FIELD] = true
                category.save!
                category_saved = true

                if category.documentation_index&.index_topic_id.nil?
                  initialize_index(category, values[:doc_initial_index], guardian)
                end
              end

              if ActiveModel::Type::Boolean.new.cast(values[:doc_include_topics])
                Sidebar::AddMissingCategoryTopics.call(
                  guardian:,
                  params: {
                    category_id: category.id,
                  },
                  options: {
                    publish_changes: !category_saved,
                  },
                ) do
                  on_failed_contract do |contract|
                    raise Discourse::InvalidParameters.new(contract.errors.full_messages.join(" "))
                  end
                  on_model_not_found(:category) { raise Discourse::NotFound }
                  on_failed_policy(:can_edit_index) { raise Discourse::InvalidAccess }
                  on_failed_policy(:visual_index_active) do |policy|
                    raise Discourse::InvalidParameters.new(policy.reason)
                  end
                  on_failed_policy(:topics_fit_in_sidebar) do |policy|
                    raise Discourse::InvalidParameters.new(policy.reason)
                  end
                  on_failure do
                    raise Discourse::InvalidParameters.new(
                            I18n.t("documentation.errors.index_patch_failed"),
                          )
                  end
                end
              end
            end
          end

          def unconfigure_category(category, guardian:)
            # Legacy indexes can be active without ever having had the Documentation type.
            category.custom_fields[CUSTOM_FIELD] = false
            category.save!
          end

          def configuration_schema
            {
              general_category_settings: {
                permissions: {
                  type: :json,
                  default: {
                    Group::AUTO_GROUPS[:everyone] => CategoryGroup.permission_types[:create_post],
                    Group::AUTO_GROUPS[:staff] => CategoryGroup.permission_types[:full],
                  },
                },
              },
              category_settings: {
                doc_initial_index: {
                  default: nil,
                  type: :json,
                  label: I18n.t("documentation.initial_sections"),
                  show_on_create: false,
                  show_on_edit: false,
                },
                doc_include_topics: {
                  default: false,
                  type: :bool,
                  label: I18n.t("documentation.include_topics"),
                  show_on_create: false,
                  show_on_edit: false,
                },
              },
              category_custom_fields: {
                CUSTOM_FIELD.to_sym => {
                  default: true,
                  type: :bool,
                  label: I18n.t("category_types.documentation.name"),
                  show_on_create: false,
                  show_on_edit: false,
                },
              },
            }
          end

          def icon
            "book"
          end

          def svg_icon
            "book"
          end

          private

          def globally_configured?
            SiteSetting.shadowed_settings.include?(:documentation_enabled)
          end

          def activation_confirmed?
            return false unless plugin_enabled?
            return true if globally_configured?

            # The process cache can reflect another admin's uncommitted activation.
            setting = SiteSetting.provider.find(:documentation_enabled)
            return SiteSetting.defaults[:documentation_enabled] unless setting

            SiteSetting.type_supervisor.to_rb_value(:documentation_enabled, setting.value)
          end

          def with_activation_lock
            # The setting may not have a row to lock on first activation.
            SiteSetting.transaction do
              DB.exec("SELECT pg_advisory_xact_lock(hashtext(?))", "documentation:activation")
              yield
            end
          end

          def refresh_after_rollback
            # The transaction lock is released before rollback callbacks run.
            with_activation_lock do
              SiteSetting.refresh!(refresh_theme_site_settings: false)
              SiteSetting.notify_clients!(:documentation_enabled)
            end
          end

          def initialize_index(category, sections, guardian)
            # The category save publishes the completed index after the transaction commits.
            if sections.nil? || sections == []
              CategoryIndexManager.call!(
                options: {
                  publish_changes: false,
                },
                params: {
                  category_id: category.id,
                  topic_id: Index::INDEX_TOPIC_ID_DIRECT,
                },
              )
            else
              unless guardian.is_admin? && guardian.can_see?(category)
                raise Discourse::InvalidAccess
              end
              IndexSaver.call(
                params: {
                  category_id: category.id,
                  sections: sections.as_json,
                },
                options: {
                  publish_changes: false,
                },
              ) do
                on_failed_step(:parse_and_validate_sections) do |step|
                  raise Discourse::InvalidParameters.new(step.error)
                end
                on_failed_step(:validate_topic_visibility) do |step|
                  raise Discourse::InvalidParameters.new(step.error)
                end
                on_failure { raise Discourse::InvalidAccess }
              end
            end
          end
        end
      end
    end
  end
end
