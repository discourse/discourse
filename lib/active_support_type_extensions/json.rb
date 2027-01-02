# frozen_string_literal: true

module ActiveSupportTypeExtensions
  class JSON < ActiveModel::Type::Value
    def serializable?(_) = false
  end
end
