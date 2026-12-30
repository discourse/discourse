# frozen_string_literal: true

require "migration/base_dropper"

class DbHelper
  REMAP_SQL = <<~SQL
    SELECT table_name::text, column_name::text, character_maximum_length
      FROM information_schema.columns
     WHERE table_schema = 'public'
       AND is_updatable = 'YES'
       AND (data_type LIKE 'char%' OR data_type LIKE 'text%')
  ORDER BY table_name, column_name
  SQL

  TRIGGERS_SQL = <<~SQL
    SELECT trigger_name::text
      FROM information_schema.triggers
     WHERE trigger_name LIKE '%_readonly'
  SQL

  # Tables where a row is nothing but the fact its unique index encodes: the
  # index covers every business column and what remains are timestamps, so
  # deleting a row whose remapped value would collide loses nothing the
  # surviving row does not already carry. Derived content re-extracts these
  # rows from their source (chat links are re-parsed from message markup).
  #
  # Adding a table requires verifying both properties. Everywhere else a
  # collision aborts the remap, as it always has: a row of a wide table (a
  # user, an emoji) carries data no surviving row holds, and silently
  # deleting one is worse than the loud failure it would replace.
  REMAP_MERGEABLE_UNIQUE_TABLES = %w[chat_message_links]

  TRUNCATABLE_COLUMNS = %w[bookmarks.name topic_links.url]

  def self.remap(
    from,
    to,
    anchor_left: false,
    anchor_right: false,
    excluded_tables: [],
    verbose: false,
    skip_max_length_violations: false
  )
    text_columns = find_text_columns(excluded_tables)

    return if text_columns.empty?

    qualifier = ->(column_name, column_qualifier) do
      column_qualifier ? %|"#{column_qualifier}"."#{column_name}"| : %|"#{column_name}"|
    end

    transforms = {
      replacement: ->(column_name, column_qualifier = nil) do
        %|REPLACE(#{qualifier.call(column_name, column_qualifier)}, :from, :to)|
      end,
      condition: ->(column_name, column_qualifier = nil) do
        qual = qualifier.call(column_name, column_qualifier)
        %|#{qual} IS NOT NULL AND #{qual} LIKE :pattern|
      end,
    }

    query_params = {
      from: from,
      to: to,
      pattern: "#{anchor_left ? "" : "%"}#{from}#{anchor_right ? "" : "%"}",
    }

    text_columns.each do |table, columns|
      deduped = deduplicate_unique_index_collisions(table, columns, transforms, query_params)
      puts "unique_duplicates_deduplicated #{table}=#{deduped}" if verbose && deduped > 0

      query_parts =
        build_transform_query_parts(table, columns, skip_max_length_violations, transforms)

      begin
        rows_updated = execute_transform(table, query_parts, query_params)
      rescue PG::StringDataRightTruncation => e
        # Provide more context in the exeption message
        raise_contextualized_transform_exception(e, table, query_parts[:length_constrained_columns])
      end

      if verbose
        skipped_counts =
          skipped_transform_counts(table, query_parts, skip_max_length_violations, query_params)

        log_transform_result(table, rows_updated, skipped_counts)
      end
    end

    finish!
  end

  def self.regexp_replace(
    pattern,
    replacement,
    flags: "gi",
    match: "~*",
    excluded_tables: [],
    verbose: false,
    skip_max_length_violations: false
  )
    text_columns = find_text_columns(excluded_tables)

    return if text_columns.empty?

    transforms = {
      replacement: ->(column_name) do
        %|REGEXP_REPLACE("#{column_name}", :pattern, :replacement, :flags)|
      end,
      condition: ->(column_name) do
        %|"#{column_name}" IS NOT NULL AND "#{column_name}" #{match} :pattern|
      end,
    }

    query_params = { pattern: pattern, replacement: replacement, flags: flags }

    text_columns.each do |table, columns|
      query_parts =
        build_transform_query_parts(table, columns, skip_max_length_violations, transforms)

      begin
        rows_updated = execute_transform(table, query_parts, query_params)
      rescue PG::StringDataRightTruncation => e
        # Provide more context in the exeption message
        raise_contextualized_transform_exception(e, table, query_parts[:length_constrained_columns])
      end

      if verbose
        skipped_counts =
          skipped_transform_counts(table, query_parts, skip_max_length_violations, query_params)
        log_transform_result(table, rows_updated, skipped_counts)
      end
    end

    finish!
  end

  def self.find(needle, anchor_left: false, anchor_right: false, excluded_tables: [])
    found = {}
    like = "#{anchor_left ? "" : "%"}#{needle}#{anchor_right ? "" : "%"}"

    DB
      .query(REMAP_SQL)
      .each do |r|
        next if excluded_tables.include?(r.table_name)

        rows = DB.query(<<~SQL, like: like)
        SELECT \"#{r.column_name}\"
          FROM \"#{r.table_name}\"
         WHERE \"#{r.column_name}\" LIKE :like
      SQL

        if rows.size > 0
          found["#{r.table_name}.#{r.column_name}"] = rows.map do |row|
            row.public_send(r.column_name)
          end
        end
      end

    found
  end

  private

  def self.finish!
    SiteSetting.refresh!
    Theme.expire_site_cache!
    SiteIconManager.ensure_optimized!
    ApplicationLayoutPreloader.banner_json_cache.clear
  end

  # REPLACE() transforms can produce a value that already exists in another
  # row under a UNIQUE index. A rebranded site whose chat message links both
  # the old and the new domain is the canonical case: remapping the old URL
  # onto the new one collides with the row that already carries it, the
  # raised PG::UniqueViolation aborts the whole remap, and the customer's
  # domain change silently never completes. Colliding stale rows are deleted
  # first; the pre-existing row is the surviving copy of the data.
  #
  # Applies only to REMAP_MERGEABLE_UNIQUE_TABLES, whose rows are pure link
  # facts (see the constant). Within those tables the scope is btree unique
  # indexes built by add_index or a UNIQUE constraint (pg_constraint-backed
  # or not). Skipped: primary keys (never text), expression keys (their
  # predicate columns cannot be compared here), and partial indexes (their
  # WHERE predicates cannot be reproduced, and rows they constrain cannot
  # block the plain UPDATE either, so leaving them untouched stays the safe
  # direction).
  def self.deduplicate_unique_index_collisions(table, columns, transforms, params)
    return 0 if REMAP_MERGEABLE_UNIQUE_TABLES.exclude?(table)
    index_rows = DB.query(<<~SQL, table: table)
        SELECT ic.relname AS index_name, a.attname::text AS column_name
          FROM pg_index i
          JOIN pg_class tc ON tc.oid = i.indrelid
          JOIN pg_class ic ON ic.oid = i.indexrelid
          JOIN pg_am am ON am.oid = ic.relam AND am.amname = 'btree'
          JOIN pg_namespace n ON n.oid = tc.relnamespace AND n.nspname = 'public'
          JOIN unnest(i.indkey) WITH ORDINALITY AS k(attnum, ord) ON true
          JOIN pg_attribute a ON a.attrelid = tc.oid AND a.attnum = k.attnum
         WHERE i.indisunique
           AND NOT i.indisprimary
           AND i.indpred IS NULL
           AND NOT (0 = ANY (i.indkey))
           AND tc.relname = :table
         ORDER BY ic.relname, k.ord
      SQL
    return 0 if index_rows.empty?

    column_names = columns.map { |c| c[:name] }
    deleted = 0

    index_rows
      .group_by(&:index_name)
      .each_value do |index_columns|
        cols = index_columns.map(&:column_name)
        (column_names & cols).each do |col|
          other_preds = (cols - [col]).map { |other| %|b."#{other}" = a."#{other}"| }.join(" AND ")
          other_preds = "TRUE" if other_preds.empty?

          deleted += DB.exec(<<~SQL, params)
            DELETE FROM "#{table}" a
             USING "#{table}" b
             WHERE #{transforms[:condition].call(col, "a")}
               AND NOT (#{transforms[:condition].call(col, "b")})
               AND #{other_preds}
               AND b."#{col}" = #{transforms[:replacement].call(col, "a")}
          SQL
        end
      end

    deleted
  end

  def self.find_text_columns(excluded_tables)
    triggers = DB.query(TRIGGERS_SQL).map(&:trigger_name).to_set
    text_columns = Hash.new { |h, k| h[k] = [] }

    DB
      .query(REMAP_SQL)
      .each do |r|
        if excluded_tables.include?(r.table_name) ||
             triggers.include?(
               Migration::BaseDropper.readonly_trigger_name(r.table_name, r.column_name),
             ) || triggers.include?(Migration::BaseDropper.readonly_trigger_name(r.table_name))
          next
        end

        text_columns[r.table_name] << {
          name: r.column_name,
          max_length: r.character_maximum_length,
        }
      end

    text_columns
  end

  def self.truncate(sql, table, column)
    if column[:max_length] && TRUNCATABLE_COLUMNS.include?("#{table}.#{column[:name]}")
      "LEFT(#{sql}, #{column[:max_length]})"
    else
      sql
    end
  end

  def self.build_transform_query_parts(table, columns, skip_max_length_violations, transforms)
    columns.each_with_object(
      { updates: [], conditions: [], skipped_sums: [], length_constrained_columns: [] },
    ) do |column, parts|
      replace = transforms[:replacement].call(column[:name])
      replace = truncate(replace, table, column)

      if column[:max_length].present?
        # Keep track of columns with length constraints for error messages
        parts[:length_constrained_columns] << "#{column[:name]}(#{column[:max_length]})"
      end

      # Build the base SQL condition clause for each column
      basic_condition = transforms[:condition].call(column[:name])

      if skip_max_length_violations && column[:max_length].present?
        # Per-column protection: preserve the original value when the transformed
        # value would exceed the column length limit. Without this, a row that
        # matches on any short column still assigns overflowing values to its
        # other constrained columns and triggers PG::StringDataRightTruncation.
        parts[:updates] << <<~SQL.strip
          "#{column[:name]}" = CASE
            WHEN LENGTH(#{replace}) <= #{column[:max_length]} THEN #{replace}
            ELSE "#{column[:name]}"
          END
        SQL

        # Extend base condition to skip updates that would violate the column length constraint
        parts[
          :conditions
        ] << "(#{basic_condition} AND LENGTH(#{replace}) <= #{column[:max_length]})"

        # Build SQL sum statements for each column to count skipped updates.
        # This will helps us know the number of updates skipped due to length constraints
        # violations on this column
        parts[:skipped_sums] << <<~SQL
          SUM (
            CASE
              WHEN #{basic_condition} AND LENGTH(#{replace}) > #{column[:max_length]} THEN 1 ELSE 0
            END
          ) AS #{column[:name]}_skipped
        SQL
      else
        parts[:updates] << %|"#{column[:name]}" = #{replace}|
        parts[:conditions] << "(#{basic_condition})"
      end
    end
  end

  def self.skipped_transform_counts(table, query_parts, skip_max_length_violations, params)
    return unless skip_max_length_violations && query_parts[:skipped_sums].any?

    skipped = DB.query_hash(<<~SQL, params).first
      SELECT #{query_parts[:skipped_sums].join(", ")}
      FROM "#{table}"
    SQL

    skipped.select { |_, count| count.to_i > 0 }
  end

  def self.log_transform_result(table, rows_updated, skipped_counts)
    return if rows_updated == 0 && skipped_counts.blank?

    message = +"#{table}=#{rows_updated}"

    if skipped_counts&.any?
      message << " SKIPPED: "
      message << skipped_counts
        .map do |column, count|
          "#{column.delete_suffix("_skipped")}: #{count} #{"update".pluralize(count)}"
        end
        .join(", ")
    end

    puts message
  end

  def self.execute_transform(table, query_parts, params)
    DB.exec(<<~SQL, params)
      UPDATE "#{table}"
        SET #{query_parts[:updates].join(", ")}
      WHERE #{query_parts[:conditions].join(" OR ")}
    SQL
  end

  def self.skipped_remap_counts(table, from, to, pattern, query_parts, skip_max_length_violations)
    return unless skip_max_length_violations && query_parts[:skipped_sums].any?

    skipped = DB.query_hash(<<~SQL, from: from, to: to, pattern: pattern).first
      SELECT #{query_parts[:skipped_sums].join(", ")}
      FROM \"#{table}\"
    SQL

    skipped.select { |_, count| count.to_i > 0 }
  end

  def self.raise_contextualized_transform_exception(error, table, columns)
    details = "columns with length constraints: #{columns.join(", ")}"

    raise PG::StringDataRightTruncation, " #{error.message.strip} (table: #{table}, #{details})"
  end
end
