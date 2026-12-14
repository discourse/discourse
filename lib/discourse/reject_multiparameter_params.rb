# frozen_string_literal: true

module Discourse
  module RejectMultiparameterParams
    CLOSING_PAREN_BYTE = ")".ord
    PATTERN = /\([0-9]+[if]?\)\z/

    def self.contains_multiparameter_key?(root)
      return false if !(root.is_a?(Hash) || root.is_a?(Array)) || root.empty?

      stack = nil
      current = root

      loop do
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

        break if stack.nil? || stack.empty?
        current = stack.pop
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

      return false if str.getbyte(-1) != CLOSING_PAREN_BYTE

      PATTERN.match?(str.valid_encoding? ? str : str.b)
    end
    private_class_method :multiparameter_key?

    module Controller
      def process_action(*)
        if Discourse::RejectMultiparameterParams.contains_multiparameter_key?(
             request.query_parameters,
           ) ||
             Discourse::RejectMultiparameterParams.contains_multiparameter_key?(
               request.request_parameters,
             )
          raise ActionController::BadRequest, "Multiparameter parameters are not supported"
        end

        super
      end
    end
  end
end
