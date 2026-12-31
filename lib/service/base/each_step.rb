# frozen_string_literal: true

module Service
  module Base
    class EachStep < Step
      include StepsHelpers

      attr_reader :steps, :item_name, :initializers

      def initialize(name, as: nil, persist: nil, &block)
        super(name)
        @item_name = as || name.to_s.singularize.to_sym
        @initializers = build_initializers(persist)
        @steps = []
        instance_exec(&block)
      end

      def run_step
        context.merge!(initializers.transform_values { initial_value(it) })
        Array
          .wrap(context[name])
          .tap do |collection|
            context[result_key].merge!(total: collection.size, skipped?: collection.empty?)
          end
          .each_with_index do |item, index|
            context.with_isolation(persist_keys: [item_name, :index, *initializers.keys]) do
              context.merge!(item_name => item, :index => index)
              steps.each { |step| step.call(instance, context) }
            end
          end
      end

      private

      def build_initializers(value)
        case value
        when nil
          {}
        when Array
          value.each_with_object({}) { |item, hash| hash.merge!(build_initializers(item)) }
        when Symbol
          { value => nil }
        when Hash
          value.transform_values { |filter| filter.is_a?(Symbol) ? Step.new(filter) : filter }
        end
      end

      def initial_value(filter)
        case filter
        when Step
          filter.call(instance, Context.build)
        when Proc
          instance.instance_exec(&filter)
        end
      end
    end
  end
end
