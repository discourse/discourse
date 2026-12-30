# frozen_string_literal: true

class SuggestedEditChange < ActiveRecord::Base
  belongs_to :suggested_edit, inverse_of: :edit_changes

  validates :start_offset,
            presence: true,
            numericality: {
              greater_than_or_equal_to: 0,
              only_integer: true,
            }

  def diff_html
    parts = []
    word_diff.each do |text, op|
      case op
      when :common
        parts << text
      when :delete
        parts << "<del class=\"diff-del\">#{text}</del>"
      when :add
        parts << "<ins class=\"diff-ins\">#{text}</ins>"
      end
    end

    "<div class=\"inline-diff\">#{parts.join}</div>"
  end

  def side_by_side_diff
    left = []
    right = []
    word_diff.each do |text, op|
      case op
      when :common
        left << text
        right << text
      when :delete
        left << "<del class=\"diff-del\">#{text}</del>"
      when :add
        right << "<ins class=\"diff-ins\">#{text}</ins>"
      end
    end

    {
      before: "<div class=\"side-by-side-diff__before\">#{left.join}</div>",
      after: "<div class=\"side-by-side-diff__after\">#{right.join}</div>",
    }
  end

  # The text around the change stops at the neighbouring changes, so a suggestion
  # never sends more than the post itself, however many changes it has.
  def context_before
    previous = suggested_edit.edit_changes[position - 1] if position > 0
    from = previous ? previous.end_offset : 0
    post_raw[from...start_offset].to_s.sub(/[ \t]+\z/, "")
  end

  def context_after
    following = suggested_edit.edit_changes[position + 1]
    to = following ? following.start_offset : post_raw.length
    post_raw[end_offset...to].to_s.sub(/\A[ \t]+/, "")
  end

  def end_offset
    start_offset + before_text.length
  end

  private

  def post_raw
    suggested_edit.post&.raw.to_s
  end

  def word_diff
    @word_diff ||= build_word_diff
  end

  def build_word_diff
    before_html = CGI.escapeHTML(before_text)
    after_html = CGI.escapeHTML(after_text)

    coalesce_adjacent_changes(ONPDiff.new(tokenize(before_html), tokenize(after_html)).short_diff)
  rescue ONPDiff::DiffLimitExceeded
    [[before_html, :delete], [after_html, :add]].reject { |text, _| text.empty? }
  end

  def tokenize(text)
    # Keep words and whitespace separate so newline-only deletions don't
    # force neighboring unchanged words into delete/add churn.
    text.scan(/[^\s]+|[ \t]+|\n+/)
  end

  def coalesce_adjacent_changes(diff)
    result = []
    del_parts = []
    add_parts = []
    pending_ws = []

    diff.each do |text, op|
      if op == :common
        if (del_parts.any? || add_parts.any?) && text.match?(/\A[ \t]+\z/)
          pending_ws << text
        else
          flush_changes(result, del_parts, add_parts, pending_ws)
          result << [text, :common]
        end
      else
        if pending_ws.any?
          ws = pending_ws.join
          del_parts << ws
          add_parts << ws
          pending_ws.clear
        end
        (op == :delete ? del_parts : add_parts) << text
      end
    end

    flush_changes(result, del_parts, add_parts, pending_ws)
    result
  end

  def flush_changes(result, del_parts, add_parts, pending_ws)
    if del_parts.any? || add_parts.any?
      result << [del_parts.join, :delete] if del_parts.any?
      result << [add_parts.join, :add] if add_parts.any?
      del_parts.clear
      add_parts.clear
    end
    pending_ws.each { |ws| result << [ws, :common] }
    pending_ws.clear
  end
end

# == Schema Information
#
# Table name: suggested_edit_changes
#
#  id                :bigint           not null, primary key
#  after_text        :text             not null
#  before_text       :text             not null
#  position          :integer          not null
#  start_offset      :integer          not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  suggested_edit_id :bigint           not null
#
# Indexes
#
#  index_suggested_edit_changes_on_suggested_edit_id_and_position  (suggested_edit_id,position) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (suggested_edit_id => suggested_edits.id) ON DELETE => cascade
#
