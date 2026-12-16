# frozen_string_literal: true

module Boards
  module LabelResolver
    def self.resolve!(payload, guardian:, board: nil)
      rows = Array(payload).map { |row| row.to_h.stringify_keys }
      names = rows.map { |row| row["tag_name"].to_s }
      visible_tags = DiscourseTagging.visible_tags(guardian)
      tags_by_name = visible_tags.where_name(names).index_by { |tag| tag.name.downcase }

      missing_names = names.reject { |name| tags_by_name.key?(name.downcase) }
      if missing_names.any?
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.unknown_tag_names", tag_names: missing_names.join(", ")),
              )
      end

      submitted =
        rows.map do |row|
          {
            "tag_id" => tags_by_name[row["tag_name"].to_s.downcase].id,
            "color" => row["color"],
            "text" => row["text"],
          }
        end

      submitted + hidden_labels(board, visible_tags)
    end

    def self.hidden_labels(board, visible_tags)
      return [] if board.nil? || board.labels.empty?

      hidden_tag_ids =
        Tag.where(id: board.label_tag_ids).where.not(id: visible_tags.select(:id)).pluck(:id)
      board.labels.select { |label| hidden_tag_ids.include?(label["tag_id"]) }
    end
    private_class_method :hidden_labels
  end
end
