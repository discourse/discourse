# frozen_string_literal: true

module Categories
  # Applies a normal category edit. Every persisted change (position, category
  # types and their settings, ACL, the save itself) runs in one transaction, so a
  # failure anywhere rolls all of it back. Nested services join that transaction
  # and only signal failure through their result, hence the explicit `fail!`s.
  # When `acl_entries` is given, the moderation ACL
  # (see Categories::UpdateModerationAcl) is replaced in that same transaction.
  # `nil` leaves the ACL alone, `[]` clears the grants. The caller provides the
  # `category` instance, which may already carry request-scoped state (such as
  # plugin param callback values).
  class UpdateCategory
    include Service::Base

    params do
      attribute :acl_entries, :array, default: nil do
        attribute :type, :symbol
        attribute :id, :integer
        attribute :permission, :string
      end
      attribute :category_types, :array
      attribute :category_type_settings
      attribute :category_type_site_settings

      validate :one_level_per_grantee

      def acl_provided?
        !acl_entries.nil?
      end

      private

      def one_level_per_grantee
        return if acl_entries.nil?

        grantees = acl_entries.map { |entry| [entry.type, entry.id] }
        errors.add(:acl_entries, :invalid) if grantees.uniq.size != grantees.size
      end
    end

    policy :can_edit_category
    policy :can_assign_moderation_acl
    step :snapshot_custom_fields
    step :ensure_category_types_available

    transaction do
      step :move_category
      step :update_category_site_settings
      step :change_category_types
      step :configure_category_type_settings
      step :merge_custom_fields
      step :apply_acl
      step :save_category
    end

    step :preload_user_fields

    private

    def can_edit_category(guardian:, category:)
      guardian.can_edit?(category)
    end

    def can_assign_moderation_acl(guardian:, params:)
      !params.acl_provided? || guardian.is_admin?
    end

    def move_category(category:, attributes:)
      position = attributes.delete(:position)
      category.move_to(position.to_i) if position
    end

    # Preflight for all added types before any mutation, so nothing is half-applied.
    def ensure_category_types_available(guardian:, category:, params:)
      return if params.category_types.nil?

      added_category_types(category, params).each do |category_type|
        type_class = Categories::TypeRegistry.get(category_type)
        fail!(category_type) unless type_class&.available_for?(guardian)
      end
    end

    # We allow updating hidden settings for the category's types, but only those
    # named in the type configuration schemas.
    def update_category_site_settings(guardian:, category:, params:)
      return if params.category_type_site_settings.blank?

      result =
        SiteSetting::Update.call(
          guardian:,
          options: {
            allow_changing_hidden: category.category_type_site_setting_names,
          },
          params: {
            settings:
              params.category_type_site_settings.map do |name, value|
                { setting_name: name, value: }
              end,
          },
        )
      fail!("site_settings") if result.failure?
    end

    def change_category_types(guardian:, category:, params:, attributes:)
      return if params.category_types.nil?

      added = added_category_types(category, params)
      removed = category.category_types.keys - new_category_types(params)

      # Custom fields that control whether a type is enabled must not be re-applied,
      # otherwise they would turn the type back on/off again.
      (added + removed).each do |category_type|
        Categories::TypeRegistry
          .get(category_type)
          .configuration_schema_keys(:category_custom_fields)
          .each { |key| attributes[:custom_fields]&.delete(key) }
      end

      removed.each do |category_type|
        result =
          Categories::Unconfigure.call(
            guardian:,
            params: {
              category_id: category.id,
              category_type:,
            },
          )
        fail!("unconfigure_#{category_type}") if result.failure?
      end
      added.each do |category_type|
        result =
          Categories::Configure.call(
            guardian:,
            params: {
              category_id: category.id,
              category_type:,
            },
          )
        fail!("configure_#{category_type}") if result.failure?
      end
    end

    # Re-runs configure_category per type so per-type category_settings are
    # persisted on edit. Each type only sees its own keys.
    def configure_category_type_settings(guardian:, category:, params:)
      category.reload
      return if params.category_type_settings.blank?

      category.category_types.each_key do |type_id|
        type_class = Categories::TypeRegistry.get(type_id)
        next unless type_class
        next if type_class.enables_plugin? && !guardian.is_admin?

        type_values =
          params.category_type_settings.slice(
            *type_class.configuration_schema_keys(:category_settings),
          )
        next if type_values.empty?

        type_class.configure_category(category, guardian:, configuration_values: type_values)
      end
    end

    def snapshot_custom_fields(category:)
      context[:old_custom_fields] = category.custom_fields.dup
    end

    def merge_custom_fields(category:, attributes:)
      pending_custom_fields = attributes.delete(:custom_fields)

      pending_custom_fields&.each do |key, value|
        if value.nil? || value == ""
          category.custom_fields.delete(key)
        elsif value.is_a?(TrueClass) || value.is_a?(FalseClass)
          category.custom_fields[key] = value.to_s
        else
          category.custom_fields[key] = value
        end
      end
    end

    def apply_acl(guardian:, category:, params:)
      return unless params.acl_provided?

      Categories::UpdateModerationAcl.call(
        guardian:,
        params: {
          category_id: category.id,
          acl_entries: params.acl_entries.map { |entry| entry.attributes.symbolize_keys },
        },
      ) { on_failure { fail!(I18n.t("categories.moderation_acl.update_failed")) } }
    end

    def save_category(guardian:, category:, attributes:, log_attributes:, old_custom_fields:)
      old_permissions = category.permissions_params
      old_permissions = { Group[:everyone].name => 1 } if old_permissions.empty?

      saved =
        CategoryUpdater.update(
          guardian,
          category,
          attributes,
          log_attributes:,
          old_permissions:,
          old_custom_fields:,
        )
      fail!("category_errors") unless saved
    end

    def preload_user_fields(guardian:, category:)
      Category.preload_user_fields!(guardian, [category])
    end

    def new_category_types(params)
      # Discussion can never be removed as a category type.
      params.category_types.compact_blank.map(&:to_sym) + [:discussion]
    end

    def added_category_types(category, params)
      new_category_types(params) - category.category_types.keys
    end
  end
end
