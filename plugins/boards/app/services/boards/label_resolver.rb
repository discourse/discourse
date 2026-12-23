# frozen_string_literal: true

module Boards
  module LabelResolver
    def self.resolve!(payload, guardian:, board: nil)
      rows = Array(payload).map { |row| row.to_h.stringify_keys }
      visible_tags = DiscourseTagging.visible_tags(guardian)
      label_tag_ids =
        visible_tags
          .where(id: rows.map { |row| submitted_tag_id(row) })
          .pluck(:id, :target_tag_id)
          .to_h { |id, target_tag_id| [id, target_tag_id || id] }

      submitted =
        rows.filter_map do |row|
          tag_id = label_tag_ids[submitted_tag_id(row)]
          next if tag_id.nil?
          { "tag_id" => tag_id, "color" => row["color"], "text" => row["text"] }
        end

      board ? with_hidden_labels(submitted, board, visible_tags) : submitted
    end

    def self.submitted_tag_id(row)
      row["tag_id"].to_s.to_i
    end
    private_class_method :submitted_tag_id

    def self.with_hidden_labels(submitted, board, visible_tags)
      return submitted if board.labels.empty?

      hidden_tag_ids =
        Tag.where(id: board.label_tag_ids).where.not(id: visible_tags.select(:id)).pluck(:id)

      board
        .labels
        .each_with_index
        .with_object(submitted.dup) do |(label, index), result|
          next if hidden_tag_ids.exclude?(label["tag_id"])
          result.insert([index, result.size].min, label)
        end
    end
    private_class_method :with_hidden_labels
  end
end
