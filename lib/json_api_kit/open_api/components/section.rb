# frozen_string_literal: true

module JsonApiKit
  module OpenApi
    class Components
      class Section
        attr_reader :name

        def initialize(name)
          @name = name
          @entries = {}
        end

        def register(key, source:, &block)
          entry = entries[key]
          return entry.ref_for(source) if entry

          build(Entry.new(name, key, source:), &block)
        end

        def to_h
          entries.values.select(&:complete?).sort_by(&:key).to_h { [it.key, it.value] }
        end

        private

        attr_reader :entries

        def build(entry, &block)
          entries[entry.key] = entry
          entry.build(&block)
        ensure
          entries.delete(entry.key) unless entry.complete?
        end
      end
    end
  end
end
