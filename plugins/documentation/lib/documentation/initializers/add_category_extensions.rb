# frozen_string_literal: true

module ::Documentation
  module Initializers
    class AddCategoryExtensions < Initializer
      module CategoryUpdatePermissions
        INDEX_PARAMS = %i[doc_index_topic_id doc_index_sections].freeze

        def self.prepended(controller)
          controller.before_action :authorize_documentation_index_params, only: :update
          controller.around_action :with_sidebar_transaction,
                                   only: :update,
                                   if: :sidebar_transaction?
        end

        private

        def including_topics_on_conversion?
          settings = params[:category_type_settings]
          Array(params[:category_types]).include?("documentation") &&
            settings.is_a?(ActionController::Parameters) &&
            ActiveModel::Type::Boolean.new.cast(settings[:doc_include_topics])
        end

        def sidebar_transaction?
          including_topics_on_conversion? ||
            (
              SiteSetting.documentation_enabled && guardian.is_admin? &&
                params.key?(:doc_index_revision) && INDEX_PARAMS.any? { |key| params.key?(key) }
            )
        end

        def with_sidebar_transaction
          @category.with_lock do
            if params.key?(:doc_index_revision) &&
                 (
                   params[:doc_index_sections].present? ||
                     (
                       params.key?(:doc_index_topic_id) &&
                         params[:doc_index_topic_id].to_s != @category.doc_index_topic_id.to_s
                     )
                 )
              revision = ::CategorySerializer.new(@category, scope: guardian).doc_index_revision
              if revision != params[:doc_index_revision]
                render_json_error(I18n.t("documentation.errors.sidebar_changed"), status: :conflict)
                next
              end
            end
            yield
            raise ActiveRecord::Rollback unless response.successful?
          end
        end

        def authorize_documentation_index_params
          if !SiteSetting.documentation_enabled || INDEX_PARAMS.none? { |key| params.key?(key) }
            return
          end

          if guardian.is_admin?
            raise Discourse::NotFound if !guardian.can_see_category?(@category)
            # Conversion requests can echo the old empty mode, including on retry.
            if params[:doc_index_topic_id].blank? && params[:doc_index_sections].blank? &&
                 (@category.doc_index_topic_id.nil? || including_topics_on_conversion?)
              params.delete(:doc_index_topic_id)
            end
            return
          end

          topic_id = params[:doc_index_topic_id]
          if params[:doc_index_sections].present? ||
               (topic_id.present? && topic_id.to_s != @category.doc_index_topic_id.to_s)
            raise Discourse::InvalidAccess
          end

          # Ordinary edits can echo the current mode or send empty optional fields.
          INDEX_PARAMS.each { |key| params.delete(key) }
        end
      end

      def apply
        plugin.add_class_method(:category, :doc_category_ids) do
          Documentation::Index.pluck(:category_id)
        end

        plugin.add_to_class(:category, :doc_category?) { doc_categories_index.present? }

        plugin.add_to_class(:category, :doc_index_topic_id) { doc_categories_index&.index_topic_id }

        plugin.add_to_serializer(:basic_category, :doc_index_topic_id) do
          object&.doc_categories_index&.index_topic_id
        end

        # Category saves reuse the client model. Clear the submitted draft so
        # an unrelated save can't replay the sidebar changes.
        plugin.add_to_serializer(:category, :doc_index_sections) { nil }

        plugin.register_category_update_param_with_callback(
          :doc_index_topic_id,
        ) do |category, value|
          Documentation::CategoryIndexManager.call(
            params: {
              category_id: category.id,
              topic_id: value,
            },
          ) { on_failed_policy(:index_editor_enabled) { raise Discourse::InvalidAccess } }
        end

        plugin.register_category_update_param_with_callback(
          :doc_index_sections,
        ) do |category, value|
          begin
            data = value.present? ? JSON.parse(value) : nil
          rescue JSON::ParserError
            raise Discourse::InvalidParameters.new(:doc_index_sections)
          end

          # Topic mode submits null here after the index topic has been assigned.
          next if data.nil?

          sections = data.is_a?(::Hash) ? data["sections"] : data
          raise Discourse::InvalidParameters.new(:doc_index_sections) if !sections.is_a?(::Array)

          if !SiteSetting.documentation_index_editor && sections.present?
            index = Documentation::Index.find_by(category_id: category.id)
            raise Discourse::InvalidAccess if index.nil? || !index.mode_direct?
          end

          result =
            Documentation::IndexSaver.call(params: { category_id: category.id, sections: sections })

          if result.failure?
            if result["result.policy.not_topic_managed"]&.failure?
              raise Discourse::InvalidAccess
            elsif (step = result["result.step.parse_and_validate_sections"])&.failure?
              raise Discourse::InvalidParameters.new(step.error)
            elsif result["result.step.validate_topic_visibility"]&.failure?
              raise Discourse::InvalidParameters.new(I18n.t("documentation.errors.private_topic"))
            end
          end
        end
      end
    end
  end
end
