# frozen_string_literal: true

module Categories
  class TypeRegistry
    COUNTS_CACHE_KEY = "category_type_counts"

    class << self
      def register(klass, plugin_identifier: nil)
        id = klass.type_id
        unless id.to_s.match?(/\A[a-z0-9_]+\z/)
          raise ArgumentError,
                "Category type_id '#{id}' must only contain lowercase letters, digits, and underscores"
        end
        if types.key?(id) && owners[id] != plugin_identifier
          raise ArgumentError,
                "Category type '#{id}' is already registered#{owners[id] ? " by #{owners[id]}" : ""}"
        end
        types[id] = klass
        owners[id] = plugin_identifier
      end

      def get(id)
        types[id.to_sym]
      end

      def get!(id)
        get(id) || raise(ArgumentError, "Unknown category type: #{id}")
      end

      def all
        types
      end

      def list(only_visible: false, guardian: nil)
        type_list = select_types(only_visible:)

        overridden_site_settings =
          if type_list.any? { |type| type.configuration_schema[:site_settings].present? }
            SiteSetting
              .provider
              .all
              .each_with_object({}) { |setting, result| result[setting.name.to_sym] = true }
          else
            {}
          end

        type_list.map { |type| type.metadata(guardian:, overridden_site_settings:) }
      end

      def summaries(only_visible: false, guardian: nil)
        select_types(only_visible:).map { |type| type.summary(guardian:) }
      end

      def default_permissions(type_ids)
        type_ids.each do |id|
          permissions =
            get(id)&.configuration_schema&.dig(:general_category_settings, :permissions, :default)
          return permissions if permissions
        end
        nil
      end

      # Match the uniqueness validator in PostgreSQL. Browsers can display
      # translated names and apply different Unicode case folding rules.
      def name_conflicts(type_list, guardian:)
        return {} if type_list.empty?

        suggestions =
          type_list.map do |type|
            settings = type[:configuration_schema][:general_category_settings]
            name = settings&.find { |setting| setting[:key] == "name" }
            DB.sql_fragment("(?, ?)", type[:id].to_s, name&.dig(:default) || type[:name])
          end

        join = <<~SQL
          JOIN (VALUES #{suggestions.join(", ")}) AS suggestions(type_id, name)
            ON LOWER(categories.name) = LOWER(suggestions.name)
        SQL

        Category
          .secured(guardian)
          .joins(join)
          .group("suggestions.type_id")
          .pluck("suggestions.type_id", "ARRAY_AGG(categories.parent_category_id)")
          .to_h
      end

      def valid?(id)
        types.key?(id.to_sym)
      end

      def owner(id)
        owners[id.to_sym]
      end

      def plugin_display_name(id)
        Discourse.plugins_by_name[owner(id)]&.humanized_name
      end

      def reset!
        @types = nil
        @owners = nil

        # Always need to re-register the core Discussion type, the system doesn't work
        # without it.
        register(Categories::Types::Discussion)
      end

      # Returns all the category type counts in a hash with the type
      # and count like this:
      #
      # {
      #   discussion: 10,
      #   support: 5,
      # }
      #
      # Relies on the find_matches method overriden by each category type
      # to return an AR relation that will be used to count the categories.
      def counts
        type_list = types.values
        return {} if type_list.empty?

        # We want to get all the counts in a single query to avoid N1
        conn = Category.connection
        select_parts =
          type_list.map do |type|
            subquery_sql = type.find_matches.select("COUNT(*)").to_sql
            alias_name = conn.quote_column_name(type.type_id.to_s)
            "(#{subquery_sql}) AS #{alias_name}"
          end
        result = conn.select_one("SELECT #{select_parts.join(", ")}")
        type_list.each_with_object({}) do |type, counts|
          counts[type.type_id] = (result[type.type_id.to_s] || 0).to_i
        end
      end

      # Every category is a discussion category unless configured otherwise,
      # so that type never has a count of its own.
      def configured_counts
        counts.except(Categories::Types::Discussion.type_id)
      end

      def non_discussion_category_ids
        types
          .values
          .reject { |type| type.type_id == :discussion }
          .flat_map { |type| type.find_matches.pluck(:id) }
          .uniq
      end

      private

      def select_types(only_visible:)
        only_visible ? types.values.select(&:visible?) : types.values
      end

      def types
        @types ||= {}
      end

      def owners
        @owners ||= {}
      end
    end
  end
end
