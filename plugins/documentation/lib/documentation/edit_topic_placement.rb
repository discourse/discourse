# frozen_string_literal: true

module Documentation
  module EditTopicPlacement
    def self.prepended(controller)
      controller.around_action :save_doc_sidebar_placement,
                               only: :update,
                               if: -> do
                                 SiteSetting.documentation_enabled &&
                                   params.dig(:post, :doc_sidebar_placement)
                               end
    end

    private

    def save_doc_sidebar_placement
      raise Discourse::InvalidAccess unless guardian.is_admin?

      placement = params[:post][:doc_sidebar_placement]
      raise Discourse::InvalidParameters unless placement.is_a?(ActionController::Parameters)

      post = Post.find(params[:id])
      guardian.ensure_can_edit!(post)

      raise Discourse::InvalidParameters unless post.is_first_post?

      category_id = placement.require(:category_id)
      topic = post.topic

      topic.with_lock do
        # Opposite moves update both categories' counters. Acquire their locks in ID order.
        Index.lock_categories([topic.category_id, category_id])

        # Core applies the requested move during the post update in this transaction.
        destination_category_id = (params[:post][:category_id] || topic.category_id).to_s.to_i
        destination_category_id =
          SiteSetting.uncategorized_category_id if destination_category_id.zero?

        PlaceTopic.call(
          params: placement.to_unsafe_h,
          guardian:,
          topic:,
          destination_category_id:,
        ) do
          on_failed_contract { raise Discourse::InvalidParameters.new(:doc_sidebar_placement) }
          on_model_not_found(:category) { raise Discourse::NotFound }
          on_failed_policy(:can_edit_index) { raise Discourse::InvalidAccess }
          on_failed_policy(:visual_index_active) do |policy|
            raise Discourse::InvalidParameters.new(policy.reason)
          end
          on_failed_policy(:topic_moves_into_category) do
            raise Discourse::InvalidParameters.new(:category_id)
          end
          on_failed_policy(:topic_visible_in_sidebar) do
            raise Discourse::InvalidParameters.new(
                    I18n.t("documentation.errors.index_editor_unavailable"),
                  )
          end
          on_failed_policy(:requested_section_exists) { raise Discourse::NotFound }
          on_failed_step(:find_or_create_root_section) do |step|
            raise Discourse::InvalidParameters.new(step.error)
          end
          on_failed_policy(:placement_is_current) do
            raise Discourse::InvalidParameters.new(
                    I18n.t("documentation.errors.index_patch_conflict"),
                  )
          end
          on_failed_policy(:section_has_room) do |policy|
            raise Discourse::InvalidParameters.new(policy.reason)
          end
          on_failure do
            raise Discourse::InvalidParameters.new(
                    I18n.t("documentation.errors.index_patch_failed"),
                  )
          end
        end

        yield

        raise ActiveRecord::Rollback unless response.successful?
      end
    end
  end
end
