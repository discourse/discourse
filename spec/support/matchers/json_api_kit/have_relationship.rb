# frozen_string_literal: true

require_relative "matcher"

module JsonApiKitMatchers
  class HaveRelationship < Matcher
    KINDS = {
      one: JsonApiKit::Declarations::Relationship::ToOne,
      many: JsonApiKit::Declarations::Relationship::ToMany,
    }.freeze

    attr_reader :name, :kind

    def initialize(name, kind)
      @name = name.to_s
      @kind = kind
      @expect_writable = false
    end

    def writable
      @expect_writable = true
      self
    end

    def satisfied?
      relationship && right_kind? && writable_satisfied? && tables_satisfied?
    end

    def description
      ["have #{kind} #{name}", *writable_clause].join(", ")
    end

    def failure_message
      unless relationship
        return "Expected #{resource} to #{description}, but it declares #{declared_names}."
      end
      return "Expected #{resource} to #{description}, but it has #{other_kind}." unless right_kind?
      return read_only_message unless writable_satisfied?
      return missing_association_message unless association_table
      table_mismatch_message
    end

    private

    attr_reader :expect_writable

    def relationship = @relationship ||= resource.relationships.pick([name]).first

    def right_kind? = relationship.instance_of?(KINDS.fetch(kind))

    def writable_satisfied? = !expect_writable || relationship.writable?

    def tables_satisfied?
      return true unless both_active_record?
      association_table && tables_agree?
    end

    def both_active_record?
      active_record?(resource) && active_record?(relationship.resource)
    end

    def active_record?(target) = target.adapter <= JsonApiKit::Adapters::ActiveRecord

    def other_kind = kind == :one ? "many" : "one"

    def declared_names = in_words(resource.relationships.names)

    def writable_clause = expect_writable ? ["writable"] : []

    def association_table
      @association_table ||= resource.schema.table_of(name.to_sym)
    rescue JsonApiKit::Adapters::ActiveRecord::Schema::MissingAssociation => error
      @missing = error.message
      nil
    end

    def related_table = relationship.resource.model.table_name

    def tables_agree? = association_table == related_table

    def read_only_message
      "Expected #{resource} to #{description}, but #{name} is read-only."
    end

    def missing_association_message
      "Expected #{resource} to #{description}, but #{resource.model} has no association " \
        "named #{name}."
    end

    def table_mismatch_message
      "Expected #{resource} to #{description}, but the association reads #{association_table} " \
        "and #{relationship.resource} reads #{related_table}."
    end
  end
end
