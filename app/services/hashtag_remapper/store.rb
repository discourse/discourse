# frozen_string_literal: true

class HashtagRemapper
  class Store
    def self.key = raise(NotImplementedError)
    def self.relation = raise(NotImplementedError)
    def self.raw_column = raise(NotImplementedError)
    def self.cooked(record) = nil
    def self.cook_options(record) = {}
    def self.raw(record) = record.public_send(raw_column)

    def self.write!(record, raw)
      record.public_send(:"#{raw_column}=", raw)
      record.save!(validate: false)
    end

    def self.candidates(old_refs)
      patterns = Array(old_refs).map { |ref| HashtagRewriter.sql_like_pattern(ref) }.uniq
      return relation.none if patterns.empty?

      column = "#{relation.table_name}.#{raw_column}"
      if patterns.one?
        relation.where("#{column} ILIKE ?", patterns.first)
      else
        relation.where("#{column} ILIKE ANY (ARRAY[?])", patterns)
      end
    end
  end
end
