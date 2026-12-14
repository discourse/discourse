# frozen_string_literal: true

require "active_support/concern"

module Discourse
  module RejectMultiparameterParams
    CLOSING_PAREN_BYTE = ")".ord
    PATTERN = /\A[a-zA-Z0-9_-]+\([0-9]+[if]?\)\z/
    private_constant :CLOSING_PAREN_BYTE, :PATTERN

    def self.contains_multiparameter_key?(root)
      return false if !(root.is_a?(Hash) || root.is_a?(Array)) || root.empty?

      stack = nil
      current = root

      while current
        if current.is_a?(Hash)
          current.each do |key, value|
            return true if multiparameter_key?(key)

            (stack ||= []) << value if value.is_a?(Hash) || value.is_a?(Array)
          end
        else
          current.each do |element|
            (stack ||= []) << element if element.is_a?(Hash) || element.is_a?(Array)
          end
        end

        current = stack&.pop
      end

      false
    end

    def self.multiparameter_key?(key)
      str =
        if key.is_a?(String)
          key
        elsif key.is_a?(Symbol)
          key.name
        else
          return false
        end

      if !str.encoding.ascii_compatible?
        begin
          str = str.encode(Encoding::UTF_8)
        rescue EncodingError
          return false
        end
      end

      return false if str.getbyte(-1) != CLOSING_PAREN_BYTE

      PATTERN.match?(str.valid_encoding? ? str : str.b)
    end
    private_class_method :multiparameter_key?

    module Controller
      extend ActiveSupport::Concern

      included { prepend_before_action :reject_multiparameter_params }

      private

      def reject_multiparameter_params
        if Discourse::RejectMultiparameterParams.contains_multiparameter_key?(
             request.query_parameters,
           ) ||
             Discourse::RejectMultiparameterParams.contains_multiparameter_key?(
               request.request_parameters,
             )
          raise ActionController::BadRequest, "Multiparameter parameters are not supported"
        end
      end
    end
  end
end
