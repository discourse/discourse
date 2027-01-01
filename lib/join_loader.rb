# frozen_string_literal: true

# Loads one record and a tree of singular (`belongs_to` / `has_one`) associations
# in a single query by LEFT JOINing them onto the relation as a derived table.
# Avoids ActiveRecord::Associations::JoinDependency's per-call AST, column-aliasing,
# and collection-deduplication overhead while hydrating standard AR records.
#
# A loader built with .new takes a relation and compiles it on each call:
#
#   LOADER = JoinLoader.new(Topic, [:category, { user: :user_option }])
#   LOADER.take(Topic.with_deleted.where(id: topic_id))
#
# For hot paths, .compile builds the query once, like Active Record's find_by
# statement cache. The block runs once per process, so every per-call, per-site or
# time-dependent value must be a `params.bind` placeholder; #take then binds its
# arguments to the placeholders in the order they were created:
#
#   LOADER =
#     JoinLoader.compile(Topic, [:category, { user: :user_option }]) do |params|
#       Topic.with_deleted.where(id: params.bind)
#     end
#   LOADER.take(topic_id)
class JoinLoader
  JoinNode = Data.define(:index, :parent_index, :sentinel, :association_name, :klass, :primary_key)
  private_constant :JoinNode

  Tree = Data.define(:nodes, :sentinels, :select_sql, :join_sql)
  private_constant :Tree

  Statement =
    Data.define(
      :query,
      :binds,
      :substitutions,
      :arity,
      :prefix,
      :suffix,
      :retryable,
      :skip_query_cache,
    )
  private_constant :Statement

  class Params
    def initialize
      @substitutes = []
    end

    def bind
      substitute = ActiveRecord::StatementCache::Substitute.new
      @substitutes << substitute
      substitute
    end

    def index_of(substitute)
      @substitutes.index { |candidate| candidate.equal?(substitute) }
    end

    def size
      @substitutes.size
    end
  end
  private_constant :Params

  # Stands in for Params when the relation is built with real values instead of compiled.
  class Values
    def initialize(values)
      @values = values
      @index = 0
    end

    def bind
      if @index >= @values.length
        raise ArgumentError, "Not enough values for the query's params.bind placeholders"
      end

      value = @values[@index]
      @index += 1
      value
    end

    def all_used?
      @index == @values.length
    end
  end
  private_constant :Values

  NO_COLUMN_TYPES = {}.freeze
  private_constant :NO_COLUMN_TYPES

  def self.compile(root_klass, associations, query_name: nil, &query)
    raise ArgumentError, "A query block is required" if !query

    new(root_klass, associations, query_name:, query:)
  end

  def initialize(root_klass, associations, query_name: nil, query: nil, &block)
    raise ArgumentError, "Use JoinLoader.compile to compile a query block" if block
    raise ArgumentError, "At least one association is required" if associations.blank?

    @root_klass = root_klass
    @associations = associations
    @query_name = query_name || "#{root_klass.name} Load"
    @query = query
    @tree = nil
    @statements = {}
  end

  # Like Relation#take: returns the first matching record, or nil. Takes the values for
  # the placeholders of a compiled loader, otherwise a relation.
  def take(*args)
    return take_bound(args) if @query

    if args.length != 1
      raise ArgumentError, "wrong number of arguments (given #{args.length}, expected 1)"
    end
    take_relation(args[0])
  end

  private

  def take_bound(values)
    # As in Active Record's find_by statement cache: an active scope would be compiled into the
    # shared statement, and non-scalar values need predicates other than the compiled equality.
    if @root_klass.current_scope ||
         values.any? { |value| ActiveRecord::StatementCache.unsupported_value?(value) }
      return take_relation(relation_for(values))
    end

    result =
      @root_klass.with_connection do |connection|
        prepared = connection.prepared_statements
        statement = (@statements[prepared] ||= compile_statement(connection))
        if values.length != statement.arity
          raise ArgumentError,
                "wrong number of arguments (given #{values.length}, expected #{statement.arity})"
        end

        binds = statement.binds.dup
        statement.substitutions.each do |bind_index, value_index|
          binds[bind_index] = binds[bind_index].with_cast_value(values[value_index])
        end

        begin
          sql =
            "#{statement.prefix}#{statement.query.sql_for(binds, connection)}#{statement.suffix}"
          # Without prepared statements, sql_for has consumed the binds, so this passes none.
          select_all(
            connection,
            sql,
            binds,
            skip_query_cache: statement.skip_query_cache,
            preparable: prepared,
            allow_retry: statement.retryable,
          )
        rescue ::RangeError
          # Out-of-range values cannot match, as in Active Record's find_by statement cache.
          return nil
        end
      end

    row = result.rows.first
    row && hydrate(result, row)
  end

  def take_relation(relation)
    validate_relation!(relation)
    return nil if relation.null_relation? || relation.where_clause.contradiction?

    result =
      @root_klass.with_connection do |connection|
        tree = (@tree ||= build_tree(connection))
        # Keeps Active Record's binds and its retry decision (raw SQL fragments are not retryable).
        inner_sql, binds, preparable, allow_retry =
          connection.send(:to_sql_and_binds, relation.limit(1).arel) # rubocop:disable Style/Send
        sql = "SELECT t0.*#{tree.select_sql}\nFROM (#{inner_sql}) t0#{tree.join_sql}"
        select_all(
          connection,
          sql,
          binds,
          skip_query_cache: relation.skip_query_cache_value,
          preparable:,
          allow_retry:,
        )
      end

    row = result.rows.first
    row && hydrate(result, row)
  end

  def select_all(connection, sql, binds, skip_query_cache:, preparable:, allow_retry:)
    if skip_query_cache
      connection.uncached do
        connection.select_all(sql, @query_name, binds, preparable:, allow_retry:)
      end
    else
      connection.select_all(sql, @query_name, binds, preparable:, allow_retry:)
    end
  end

  def relation_for(values)
    params = Values.new(values)
    relation = @query.call(params)
    if !params.all_used?
      raise ArgumentError, "More values than the query's params.bind placeholders"
    end
    relation
  end

  def compile_statement(connection)
    params = Params.new
    relation = @query.call(params)
    validate_relation!(relation)
    # Active Record casts the offset to an integer, so it cannot be a placeholder.
    if relation.offset_value
      raise ArgumentError, "offset is not supported in a compiled query; pass a relation instead"
    end

    query, binds = connection.cacheable_query(ActiveRecord::StatementCache, relation.limit(1).arel)
    substitutions = []
    binds.each_with_index do |bind, index|
      if ActiveModel::Attribute === bind && ActiveRecord::StatementCache::Substitute === bind.value
        substitutions << [index, params.index_of(bind.value)].freeze
      elsif !(ActiveModel::Attribute === bind && bind.name == "LIMIT")
        name = ActiveModel::Attribute === bind ? bind.name : bind.class.name
        raise ArgumentError,
              "#{name} would be compiled into the shared statement with a fixed value; use params.bind or pass a relation"
      end
    end
    if substitutions.map(&:last).uniq.size != params.size
      raise ArgumentError, "Every params.bind must be used as a value in the relation's conditions"
    end

    tree = (@tree ||= build_tree(connection))
    Statement.new(
      query:,
      binds: binds.freeze,
      substitutions: substitutions.freeze,
      arity: params.size,
      prefix: "SELECT t0.*#{tree.select_sql}\nFROM (".freeze,
      suffix: ") t0#{tree.join_sql}".freeze,
      retryable: query.retryable,
      skip_query_cache: relation.skip_query_cache_value,
    )
  end

  def validate_relation!(relation)
    if !relation.is_a?(ActiveRecord::Relation) || relation.klass != @root_klass
      raise ArgumentError, "Expected a #{@root_klass.name} ActiveRecord::Relation"
    end
    if relation.eager_load_values.any? || relation.includes_values.any? ||
         relation.preload_values.any?
      raise ArgumentError, "Pass associations to JoinLoader instead of eager_load/includes/preload"
    end
    # The query cache would serve locked reads, and these options would otherwise be dropped silently.
    if relation.lock_value || relation.readonly_value || relation.strict_loading_value ||
         relation.limit_value
      raise ArgumentError, "lock, readonly, strict_loading and limit are not supported"
    end
  end

  def build_tree(connection)
    nodes = []
    selects = +""
    joins = +""
    collect_nodes(@root_klass, 0, @associations, nodes, selects, joins, connection)

    Tree.new(
      nodes: nodes.freeze,
      sentinels: nodes.map(&:sentinel).freeze,
      select_sql: selects.freeze,
      join_sql: joins.freeze,
    )
  end

  def collect_nodes(parent_klass, parent_index, spec, nodes, selects, joins, connection)
    normalize_spec(spec).each do |assoc_name, nested_spec|
      reflection = validate_reflection!(parent_klass, assoc_name)
      target_klass = reflection.klass
      # An outer LIMIT would bound duplicate rows, but costs more planning time than the joins save.
      if !unique_key?(connection, target_klass, reflection.join_primary_key)
        raise ArgumentError,
              "#{reflection.macro} :#{assoc_name} on #{parent_klass.name} needs a unique index on #{target_klass.table_name}.#{reflection.join_primary_key}"
      end
      target_pk = target_klass.primary_key
      if target_pk.blank? || target_pk.is_a?(Array)
        raise ArgumentError, "#{target_klass.name} must have a single primary key"
      end

      index = nodes.length + 1
      alias_name = "t#{index}"
      sentinel = "__jl#{index}"

      quoted_table = connection.quote_table_name(target_klass.table_name)
      quoted_pk = connection.quote_column_name(reflection.join_primary_key)
      quoted_fk = connection.quote_column_name(reflection.join_foreign_key)

      selects << %Q{, NULL AS "#{sentinel}", #{alias_name}.*}
      joins << "\nLEFT JOIN #{quoted_table} #{alias_name} ON #{alias_name}.#{quoted_pk} = t#{parent_index}.#{quoted_fk}"

      nodes << JoinNode.new(
        index:,
        parent_index:,
        sentinel:,
        association_name: reflection.name,
        klass: target_klass,
        primary_key: target_pk.to_s,
      )

      if nested_spec
        collect_nodes(target_klass, index, nested_spec, nodes, selects, joins, connection)
      end
    end
  end

  def normalize_spec(spec)
    case spec
    when Symbol, String
      [[spec.to_sym, nil]]
    when Array
      spec.flat_map { |item| normalize_spec(item) }
    when Hash
      spec.map { |name, nested| [name.to_sym, nested] }
    else
      raise ArgumentError, "Unsupported association specification: #{spec.inspect}"
    end
  end

  def validate_reflection!(parent_klass, assoc_name)
    reflection = parent_klass.reflect_on_association(assoc_name)
    raise ArgumentError, "Unknown association :#{assoc_name} on #{parent_klass.name}" if !reflection
    if reflection.macro != :belongs_to && reflection.macro != :has_one
      raise ArgumentError,
            "JoinLoader only supports belongs_to and has_one (got #{reflection.macro} :#{assoc_name} on #{parent_klass.name})"
    end
    if reflection.polymorphic? || reflection.type
      raise ArgumentError,
            "Polymorphic association :#{assoc_name} on #{parent_klass.name} is not supported"
    end
    if reflection.through_reflection?
      raise ArgumentError,
            "Through association :#{assoc_name} on #{parent_klass.name} is not supported"
    end
    if reflection.scope
      raise ArgumentError,
            "Scoped association :#{assoc_name} on #{parent_klass.name} is not supported"
    end
    if reflection.join_primary_key.is_a?(Array) || reflection.join_foreign_key.is_a?(Array)
      raise ArgumentError,
            "Composite keys on :#{assoc_name} on #{parent_klass.name} are not supported"
    end
    target_klass = reflection.klass
    # A `def self.default_scope` override leaves default_scopes empty; Active Record detects it the same way.
    default_scoped =
      target_klass.default_scopes.any? ||
        !ActiveRecord::Base.is_a?(target_klass.method(:default_scope).owner)
    if default_scoped || target_klass.finder_needs_type_condition?
      raise ArgumentError,
            "Target model #{target_klass.name} for :#{assoc_name} needs a default scope or STI type condition, which is not supported"
    end

    reflection
  end

  def unique_key?(connection, klass, column)
    column = column.to_s
    return true if klass.primary_key == column

    connection
      .schema_cache
      .indexes(klass.table_name)
      .any? do |index|
        index.unique && index.valid? && index.columns == [column] && index.where.blank?
      end
  end

  def hydrate(result, row)
    tree = @tree
    nodes = tree.nodes
    sentinels = tree.sentinels
    columns = result.columns
    len = columns.length

    root_attrs = {}
    root_attribute_types = @root_klass.attribute_types
    root_column_types = nil
    first_sentinel = sentinels[0]
    i = 0
    while i < len && (column = columns[i]) != first_sentinel
      root_attrs[column] = row[i]
      # Columns the relation selects beyond the schema need the result's types, as in find_by_sql.
      # Result#column_types would build a hash of every column on each call.
      if !root_attribute_types.key?(column) && (type = result.send(:column_type, column, i, nil)) # rubocop:disable Style/Send
        (root_column_types ||= {})[column] = type
      end
      i += 1
    end

    hashes = Array.new(nodes.length + 1)
    part = 0
    current = nil
    next_sentinel = first_sentinel
    while i < len
      column = columns[i]
      if column == next_sentinel
        part += 1
        current = hashes[part] = {}
        next_sentinel = sentinels[part]
      else
        current[column] = row[i]
      end
      i += 1
    end

    # A compiled statement keeps the projection it was built with, so drop columns ignored since.
    root_ignored = @root_klass.ignored_columns
    root_ignored.each { |name| root_attrs.delete(name) } if !root_ignored.empty?

    records = Array.new(nodes.length + 1)
    records[0] = @root_klass.instantiate(root_attrs, root_column_types || NO_COLUMN_TYPES)

    nodes.each do |node|
      parent = records[node.parent_index]
      next if !parent

      attrs = hashes[node.index]
      child = nil
      if attrs[node.primary_key]
        klass = node.klass
        ignored = klass.ignored_columns
        ignored.each { |name| attrs.delete(name) } if !ignored.empty?
        if !klass.only_columns.empty?
          columns_hash = klass.columns_hash
          attrs.select! { |name, _| columns_hash.key?(name) }
        end
        child = records[node.index] = klass.instantiate(attrs, NO_COLUMN_TYPES)
      end

      association = parent.association(node.association_name)
      # Assigning #target= marks the association loaded (including nil) so callers don't re-query.
      association.target = child
      association.set_inverse_instance(child) if child
    end

    records[0]
  end
end
