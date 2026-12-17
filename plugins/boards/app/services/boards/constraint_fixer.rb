# frozen_string_literal: true

module Boards
  module ConstraintFixer
    def self.resolve(fix, board:)
      fix ||= {}
      category_value = fix["category_id"].presence
      category_id = Integer(category_value.to_s, 10, exception: false) if category_value
      tag_names = Array(fix["tag_names"]).uniq
      tag_ids = Tag.where(id: board.tag_ids, name: tag_names).ids

      if (category_value && board.category_ids.exclude?(category_id)) ||
           tag_ids.size != tag_names.size
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.topic_does_not_match_constraints"),
              )
      end

      { category_id:, tag_ids_to_add: tag_ids }
    end
  end
end
