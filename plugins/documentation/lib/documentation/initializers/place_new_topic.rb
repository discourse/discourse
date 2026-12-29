# frozen_string_literal: true

module Documentation
  module Initializers
    class PlaceNewTopic < Initializer
      module TopicPlacement
        attr_accessor :doc_sidebar_placement
      end

      def apply
        plugin.add_permitted_post_create_param(:doc_sidebar_section_id)
        plugin.add_permitted_post_create_param(:doc_sidebar_new_section)

        plugin.on(:before_create_topic) do |topic, creator|
          section_id, title =
            creator.opts.values_at(:doc_sidebar_section_id, :doc_sidebar_new_section)
          next if section_id.blank? && title.blank?
          guardian = creator.guardian
          unless guardian.is_admin? && guardian.can_see?(topic.category)
            raise Discourse::InvalidAccess
          end
          if !topic.visible? || topic.archetype != Archetype.default ||
               ActiveModel::Type::Boolean.new.cast(creator.opts[:shared_draft]) ||
               !::Category.lock.find(topic.category_id).documentation_visual_index_active?
            raise Discourse::InvalidParameters.new(
                    I18n.t("documentation.errors.index_editor_unavailable"),
                  )
          end
          if section_id.present? && title.present?
            raise Discourse::InvalidParameters.new(:doc_sidebar_section_id)
          end
          topic.doc_sidebar_placement = [guardian, section_id, title]
        end

        # A stale placement must roll back creation of the topic as well.
        plugin.add_model_callback(:topic, :after_create) do
          next unless doc_sidebar_placement
          guardian, section_id, title = doc_sidebar_placement
          if title.present?
            section_id =
              FindOrCreateSection.call(guardian:, params: { category_id:, title: }) do
                on_success { |section:| section.id }
                on_failed_contract { raise Discourse::InvalidParameters.new(:title) }
                on_failed_policy(:section_has_room) do |policy|
                  raise Discourse::InvalidParameters.new(policy.reason)
                end
                on_failed_policy(:sidebar_has_room) do |policy|
                  raise Discourse::InvalidParameters.new(policy.reason)
                end
                on_failure do
                  raise Discourse::InvalidParameters.new(
                          I18n.t("documentation.errors.index_editor_unavailable"),
                        )
                end
              end
          end
          IndexPatcher.call(
            guardian:,
            params: {
              operation: "add_topic_links",
              section_id:,
              category_id:,
              topic_ids: [id],
            },
          ) do
            on_failed_step(:prepare_patch) do |step|
              raise Discourse::InvalidParameters.new(step.error)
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
  end
end
