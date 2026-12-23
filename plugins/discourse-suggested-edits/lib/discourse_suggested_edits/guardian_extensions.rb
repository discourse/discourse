# frozen_string_literal: true

module DiscourseSuggestedEdits
  module GuardianExtensions
    def can_suggest_edit?(post)
      return false unless SiteSetting.suggested_edits_enabled
      return false unless user
      return false unless post && can_see?(post)
      return false unless suggested_edits_post_writable?(post)

      suggest_group_ids = SiteSetting.suggested_edits_suggest_groups_map
      return false if suggest_group_ids.blank?
      return false unless user.in_any_groups?(suggest_group_ids)

      topic = post.topic
      return false unless topic

      included_category_ids = SiteSetting.suggested_edits_included_categories_map
      included_tag_names =
        SiteSetting.suggested_edits_included_tags.to_s.split("|").map(&:strip).reject(&:blank?)

      included_category_ids.include?(topic.category_id) ||
        (included_tag_names.present? && topic.tags.map(&:name).intersect?(included_tag_names))
    end

    def can_update_suggested_edit?(suggested_edit)
      return false unless SiteSetting.suggested_edits_enabled
      return false unless user
      return false unless suggested_edit&.post && can_see?(suggested_edit.post)
      return false unless suggested_edit.user_id == user.id

      true
    end

    def can_review_suggested_edits_in_topic_list?
      return false unless SiteSetting.suggested_edits_enabled
      return false unless user
      return true if user.admin?

      review_group_ids = SiteSetting.suggested_edits_review_groups_map
      review_group_ids.present? && user.in_any_groups?(review_group_ids)
    end

    def can_review_suggested_edits_for_post?(post)
      return false unless SiteSetting.suggested_edits_enabled
      return false unless user
      return false unless post && can_see?(post)

      post&.user_id == user.id || can_review_suggested_edits_in_topic_list?
    end

    def can_review_suggested_edit?(suggested_edit)
      can_review_suggested_edits_for_post?(suggested_edit.post)
    end

    # Approving your own suggestion amounts to editing the post yourself.
    def can_apply_suggested_edit?(suggested_edit)
      return false unless can_review_suggested_edit?(suggested_edit)
      return false unless suggested_edits_post_writable?(suggested_edit.post)

      suggested_edit.user_id != user.id || can_reword_suggested_edit?(suggested_edit)
    end

    # Reviewers can always reword a change. Authors may only approve one unless
    # they could make the same edit themselves.
    def can_reword_suggested_edit?(suggested_edit)
      return false unless can_review_suggested_edit?(suggested_edit)
      return false unless suggested_edits_post_writable?(suggested_edit.post)

      can_review_suggested_edits_in_topic_list? || can_edit_post?(suggested_edit.post)
    end

    # Suggestions are markdown edits, and raw HTML posts skip the sanitizing cook.
    def suggested_edits_post_writable?(post)
      return false if post.blank? || post.trashed? || post.topic.blank? || post.topic.trashed?

      post.post_number == 1 && post.cook_method == Post.cook_methods[:regular] && !is_silenced? &&
        !post.topic.archived? && (is_staff? || !post.locked?)
    end
  end
end
