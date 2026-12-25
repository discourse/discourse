# frozen_string_literal: true

class SuggestedEditChangeSerializer < ApplicationSerializer
  PREVIEW_CONTEXT_LENGTH = 90

  attributes :id,
             :position,
             :before_text,
             :after_text,
             :diff_html,
             :side_by_side_before_html,
             :side_by_side_after_html,
             :preview_context_before,
             :preview_context_after,
             :context_before,
             :context_after

  def side_by_side_before_html
    side_by_side_diff[:before]
  end

  def side_by_side_after_html
    side_by_side_diff[:after]
  end

  def context_before
    @context_before ||= object.context_before
  end

  def context_after
    @context_after ||= object.context_after
  end

  def preview_context_before
    context_before.last(PREVIEW_CONTEXT_LENGTH)
  end

  def preview_context_after
    context_after.first(PREVIEW_CONTEXT_LENGTH)
  end

  private

  def side_by_side_diff
    @side_by_side_diff ||= object.side_by_side_diff
  end
end
