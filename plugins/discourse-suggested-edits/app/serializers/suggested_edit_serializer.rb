# frozen_string_literal: true

class SuggestedEditSerializer < ApplicationSerializer
  attributes :id,
             :post_id,
             :raw_suggestion,
             :base_post_version,
             :status,
             :reason,
             :created_at,
             :updated_at,
             :applied_at,
             :can_apply,
             :can_reword,
             :post_writable,
             :rendered_preview

  has_one :user, serializer: BasicUserSerializer, embed: :objects
  has_one :applied_by, serializer: BasicUserSerializer, embed: :objects
  has_many :edit_changes, serializer: SuggestedEditChangeSerializer, embed: :objects, key: :changes

  # Both quote the post as it was, which may have been redacted since.
  def include_raw_suggestion?
    object.pending? && !@options[:summary]
  end

  def include_edit_changes?
    object.pending?
  end

  def can_apply
    scope.can_apply_suggested_edit?(object)
  end

  def can_reword
    scope.can_reword_suggested_edit?(object)
  end

  def post_writable
    scope.suggested_edits_post_writable?(object.post)
  end

  def rendered_preview
    DiscourseSuggestedEdits::RenderedPreview.call(object)
  end

  def include_rendered_preview?
    !!@options[:include_rendered_preview]
  end
end
