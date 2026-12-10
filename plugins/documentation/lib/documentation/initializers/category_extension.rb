# frozen_string_literal: true

module ::Documentation
  module Initializers
    module CategoryExtension
      def self.prepended(base)
        base.has_one :documentation_index,
                     class_name: "Documentation::Index",
                     foreign_key: :category_id,
                     dependent: :destroy
      end

      def documentation_visual_index_active?
        return false unless documentation_index&.mode_direct?
        !Documentation::Categories::Types::Documentation.removed_from?(self)
      end
    end
  end
end
