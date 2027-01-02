# frozen_string_literal: true

require "strscan"

module DiscourseDataExplorer
  module DataExplorer
    # the lookbehind skips `::type` casts
    PARAM_REGEX = /(?<!:):([a-zA-Z_][a-zA-Z0-9_]*)/

    # Used for ftype calls, see https://www.rubydoc.info/gems/pg/0.17.1/PG%2FResult:ftype
    # and /usr/include/postgresql/server/catalog/pg_type_d.h
    PG_TYPE_OID_JSON = 114
    PG_TYPE_OID_JSON_ARRAY = 199
    PG_TYPE_OID_JSONB = 3802
    PG_TYPE_OID_JSONB_ARRAY = 3807
    PG_TYPE_OIDS_JSON = [
      PG_TYPE_OID_JSON,
      PG_TYPE_OID_JSON_ARRAY,
      PG_TYPE_OID_JSONB,
      PG_TYPE_OID_JSONB_ARRAY,
    ]
    PG_TYPE_OID_TEXT = 25
    PG_TYPE_OID_DATE = 1082
    PG_TYPE_OID_TIMESTAMP = 1114

    JOIN_TABLE_ID_COLUMNS = %w[
      user_badge_id
      group_user_id
      topic_user_id
      category_user_id
      topic_allowed_user_id
      topic_allowed_group_id
      associated_group_id
      watched_word_group_id
    ]

    # Run a data explorer query on the currently connected database.
    #
    # @param [Query] query the Query object to run
    # @param [Hash] params the colon-style query parameters for the query
    # @param [Hash] opts hash of options
    #   explain - include a query plan in the result
    # @return [Hash]
    #   error - any exception that was raised in the execution. Check this
    #     first before looking at any other fields.
    #   pg_result - the PG::Result object
    #   duration_nanos - the query duration, in nanoseconds
    #   explain - the query
    def self.run_query(query, req_params = {}, opts = {})
      run_query_with_values(query, query.cast_params(req_params, opts), opts)
    rescue ValidationError => e
      { error: e, duration_nanos: 0 }
    end

    # Execute a query binding an already-resolved hash of parameter values,
    # skipping the declared-parameter casting `run_query` does. Callers with
    # undeclared parameters, such as a workflow's raw SQL node, use this directly.
    def self.run_query_with_values(query, values = {}, opts = {})
      opts = opts.merge(explain: false) if opts[:explain] && !opts[:current_user]&.admin?

      # Safety checks
      # see test 'doesn't allow you to modify the database #2'
      if query.sql =~ /;/
        err = ValidationError.new(I18n.t("js.errors.explorer.no_semicolons"))
        return { error: err, duration_nanos: 0 }
      end

      executable_sql = nil
      binds = []
      begin
        executable_sql, binds =
          rewrite_to_binds(strip_comments(query.sql), values, bind_oid_hints(query))
      rescue ValidationError => e
        return { error: e, duration_nanos: 0 }
      end

      time_start, time_end, explain, err, result = nil
      begin
        ActiveRecord::Base.connection.transaction do
          # Setting transaction to read only prevents shoot-in-foot actions like SELECT FOR UPDATE
          # see test 'doesn't allow you to modify the database #1'
          DB.exec "SET TRANSACTION READ ONLY"
          # Set a statement timeout so we can't tie up the server
          DB.exec "SET LOCAL statement_timeout = 10000"

          # Add trusted instrumentation after removing comments from the stored query.
          started_by = opts[:current_user]&.username
          sql = <<~SQL
            /*
            * DiscourseDataExplorer Query
            * Query: /admin/plugins/discourse-data-explorer/queries/#{query.id}
            #{"* Started by: #{started_by}" if started_by}
            */
            WITH query AS (
            #{executable_sql}
            ) SELECT * FROM query
            LIMIT #{opts[:limit] || SiteSetting.data_explorer_query_result_limit}
          SQL

          time_start = Time.now

          result = ActiveRecord::Base.connection.raw_connection.async_exec_params(sql, binds)
          result.check # make sure it's done
          time_end = Time.now

          if opts[:explain]
            explain =
              ActiveRecord::Base
                .connection
                .raw_connection
                .async_exec_params("EXPLAIN #{executable_sql}", binds)
                .map { |row| row["QUERY PLAN"] }
                .join("\n")
          end

          # All done. Issue a rollback anyways, just in case
          # see test 'doesn't allow you to modify the database #1'
          raise ActiveRecord::Rollback
        end
      rescue Exception => ex
        err = ex
        time_end = Time.now
      end

      {
        error: err,
        pg_result: result,
        duration_secs: time_end - time_start,
        explain: explain,
        params_full: values,
      }
    end

    # Walk the SQL once with PostgreSQL's own lexical rules, yielding each span
    # as [type, text] in order. `type` is one of :code, :string, :identifier,
    # :dollar_quote, :line_comment, :block_comment. Only :code spans hold syntax
    # a parameter marker can affect; every literal kind is reported so callers
    # can leave it alone. Unterminated constructs are yielded whole so that
    # PostgreSQL reports the syntax error.
    def self.scan_sql_segments(sql)
      scanner = StringScanner.new(sql)

      until scanner.eos?
        start = scanner.pos
        if scanner.scan(/--[^\n]*/)
          yield :line_comment, scanner.matched
        elsif scanner.scan(%r{/\*})
          depth = 1
          while depth > 0 && scanner.skip_until(%r{\*/|/\*})
            depth += scanner.matched == "/*" ? 1 : -1
          end
          scanner.terminate if depth > 0
          yield :block_comment, sql[start...scanner.pos]
        elsif scanner.match?(/'/)
          # backslash escapes only apply to E'' strings
          e_string = sql[0...scanner.pos].match?(/(?<![\w"])[eE]\z/)
          pattern = e_string ? /'(?:''|[^'\\]|\\.)*'/m : /'(?:''|[^'])*'/
          yield :string, scanner.scan(pattern) || scan_rest(scanner)
        elsif scanner.match?(/"/)
          yield :identifier, scanner.scan(/"(?:""|[^"])*"/) || scan_rest(scanner)
        elsif scanner.match?(/\$\w*\$/)
          yield :dollar_quote, scanner.scan(/\$(\w*)\$.*?\$\1\$/m) || scan_rest(scanner)
        else
          yield :code, scanner.scan(%r{[^-/'"$]+}) || scanner.getch
        end
      end
    end
    private_class_method :scan_sql_segments

    # Rewrite each `:name` marker that sits in code position to a positional
    # `$N` placeholder and collect its value, so PostgreSQL binds the values out
    # of band instead of us splicing them into the SQL text. Markers inside any
    # literal are left untouched. A list value expands to a comma-separated run
    # of placeholders so `IN (:ids)` keeps working, and an empty list becomes
    # `NULL`. A marker inside a dollar-quoted literal cannot be bound at all, so
    # it is rejected rather than silently left as literal text.
    def self.rewrite_to_binds(sql, params, bind_oid_hints = {})
      return sql, [] if params.blank?

      values = params.transform_keys(&:to_s)
      binds = []
      slots = {}
      result = +""

      scan_sql_segments(sql) do |type, text|
        case type
        when :code
          result << text.gsub(PARAM_REGEX) do |matched|
            name = $1
            if values.key?(name)
              slots[name] ||= placeholders_for(values[name], binds, bind_oid_hints[name])
            else
              matched
            end
          end
        when :dollar_quote
          if text.scan(PARAM_REGEX).any? { |match| values.key?(match.first) }
            raise ValidationError.new("Parameters cannot be used inside dollar-quoted literals")
          end
          result << text
        else
          result << text
        end
      end

      [result, binds]
    end

    # Postgres can't infer a type for a parameter used only somewhere like a
    # bare `:param IS NULL`, so bind these declared types explicitly rather
    # than leaving them unknown. `time` is left out: its value is formatted as
    # a full timestamp string, which isn't valid input for a bare `time` column.
    DECLARED_TYPE_OIDS = {
      string: PG_TYPE_OID_TEXT,
      string_list: PG_TYPE_OID_TEXT,
      date: PG_TYPE_OID_DATE,
      datetime: PG_TYPE_OID_TIMESTAMP,
    }.freeze

    def self.bind_oid_hints(query)
      query
        .params
        .each_with_object({}) do |param, hints|
          oid = DECLARED_TYPE_OIDS[param.type]
          hints[param.identifier.to_s] = oid if oid
        end
    end
    private_class_method :bind_oid_hints

    def self.placeholders_for(value, binds, oid_hint)
      # A fixed NULL token preserves the old literal's contextual type inference
      # without interpolating any user-provided text into the SQL.
      return "NULL" if value.nil?

      if value.is_a?(Array)
        return "NULL" if value.empty?
        value
          .map do |element|
            next "NULL" if element.nil?

            binds << bind_for(element, oid_hint)
            "$#{binds.length}"
          end
          .join(", ")
      else
        binds << bind_for(value, oid_hint)
        "$#{binds.length}"
      end
    end
    private_class_method :placeholders_for

    # Mirror how an inlined literal used to be typed: numbers and booleans carry
    # their PostgreSQL type so results decode back to the same Ruby class, while
    # everything else binds as an unknown-typed literal that the surrounding
    # expression coerces and that reads back as text, unless `oid_hint` overrides it.
    def self.bind_for(value, oid_hint = nil)
      case value
      when Integer
        { value: value.to_s, type: 20 }
      when Float
        { value: value.to_s, type: 701 }
      when true, false
        { value: value.to_s, type: 16 }
      when Time
        { value: value.utc.iso8601, type: oid_hint || 0 }
      else
        { value: value.to_s, type: oid_hint || 0 }
      end
    end
    private_class_method :bind_for

    def self.strip_comments(sql)
      result = +""
      scan_sql_segments(sql) do |type, text|
        case type
        when :line_comment
          # dropped; its trailing newline is a separate code span
        when :block_comment
          result << " "
        else
          result << text
        end
      end
      result
    end

    def self.scan_rest(scanner)
      scanner.rest.tap { scanner.terminate }
    end
    private_class_method :scan_rest

    def self.extra_data_pluck_fields
      @extra_data_pluck_fields ||= {
        user: {
          class: User,
          fields: %i[id username uploaded_avatar_id],
          serializer: BasicUserSerializer,
        },
        badge: {
          class: Badge,
          fields: %i[id name badge_type_id description icon image_upload_id system],
          include: %i[badge_type image_upload],
          serializer: SmallBadgeSerializer,
        },
        post: {
          class: Post,
          fields: %i[
            id
            topic_id
            post_number
            cooked
            user_id
            post_type
            deleted_at
            deleted_by_id
            hidden
          ],
          include: [:user, { topic: :category }],
          serializer: SmallPostWithExcerptSerializer,
        },
        topic: {
          class: Topic,
          fields: %i[id title fancy_title slug posts_count locale],
          serializer: BasicTopicSerializer,
        },
        tag_group: {
          class: TagGroup,
          fields: %i[id name],
          only: %i[id name],
        },
        group: {
          class: Group,
          ignore: true,
        },
        category: {
          class: Category,
          ignore: true,
        },
        reviewable: {
          class: Reviewable,
          ignore: true,
        },
        reltime: {
          ignore: true,
        },
        html: {
          ignore: true,
        },
        json: {
          ignore: true,
        },
      }
    end

    def self.column_regexes
      @column_regexes ||=
        extra_data_pluck_fields.filter_map do |key, val|
          [/#{val[:class].to_s.underscore}_id$/, key] if val[:class]
        end + [[/_(by|editor)_id$/, :user]]
    end

    def self.relation_for(col)
      prefix = col[/^(\w+)\$/, 1]&.to_sym
      return prefix if extra_data_pluck_fields.key?(prefix)
      return if JOIN_TABLE_ID_COLUMNS.include?(col)

      column_regexes.find { |rgx, _| rgx.match?(col) }&.last
    end

    def self.add_extra_data(pg_result, guardian:)
      needed_classes = {}
      ret = {}
      col_map = {}
      hidden = {}
      pg_result.fields.each_with_index do |col, idx|
        if (cls = relation_for(col))
          (needed_classes[cls] ||= []) << idx
        elsif col =~ /^\w+_url$/
          col_map[idx] = "url"
        elsif col =~ /^\w+_payload$/ || col == "payload" ||
              PG_TYPE_OIDS_JSON.include?(pg_result.ftype(idx))
          col_map[idx] = "json"
        end
      end

      needed_classes.each do |cls, column_nums|
        support_info = extra_data_pluck_fields[cls]
        next unless support_info

        column_nums.each { |col_n| col_map[col_n] = cls }
        next if support_info[:ignore]

        ids = Set.new
        column_nums.each { |col_n| ids.merge(pg_result.column_values(col_n)) }
        ids.delete nil
        ids.map! &:to_i
        ids = ids.take(SiteSetting.data_explorer_query_result_limit)

        object_class = support_info[:class]
        all_objs = object_class
        all_objs = all_objs.with_deleted if all_objs.respond_to? :with_deleted
        all_objs =
          all_objs
            .select(support_info[:fields])
            .where(id: ids.sort)
            .includes(support_info[:include])
            .order(:id)

        if guardian
          case cls
          when :post
            allowed = guardian.can_see_topic_ids(topic_ids: all_objs.map(&:topic_id)).to_set
            visible_post_types = Topic.visible_post_types(guardian.user)

            all_objs, denied =
              all_objs.partition do |post|
                next true if guardian.is_admin?
                next false if !allowed.include?(post.topic_id)
                next false if visible_post_types.exclude?(post.post_type)
                if guardian.is_moderator? ||
                     guardian.is_category_group_moderator?(post.topic.category)
                  next true
                end

                (!post.trashed? || guardian.can_see_deleted_post?(post)) &&
                  (!post.hidden? || guardian.can_see_hidden_post?(post))
              end
          when :topic
            allowed = guardian.can_see_topic_ids(topic_ids: ids).to_set
            all_objs, denied = all_objs.partition { |topic| allowed.include?(topic.id) }
          end

          hidden[cls] = denied.map(&:id) if denied.present? && SiteSetting.detailed_404
        end

        opts = { each_serializer: support_info[:serializer] }
        opts[:only] = support_info[:only] if support_info[:only]
        opts[:scope] = guardian if guardian
        ret[cls] = ActiveModel::ArraySerializer.new(all_objs, **opts)
      end
      [ret, col_map, hidden]
    end

    def self.sensitive_column_names
      %w[
        topic_views.ip_address
        users.ip_address
        users.registration_ip_address
        user_ip_address_histories.ip_address
        user_auth_tokens.client_ip
        user_auth_token_logs.client_ip
        incoming_links.ip_address
        topic_link_clicks.ip_address
        user_histories.ip_address
        email_tokens.email
        user_emails.email
        user_emails.normalized_email
        invites.email
        user_histories.email
        email_logs.to_address
        posts.raw_email
        badge_posts.raw_email
        email_tokens.token_hash
        post_reply_keys.reply_key
        api_keys.key_hash
        user_api_keys.key_hash
        site_settings.value
        user_auth_tokens.auth_token
        user_auth_tokens.prev_auth_token
        retired_user_auth_tokens.token_hash
        retired_user_auth_tokens.previous_token_hash
        user_auth_token_logs.auth_token
        user_passwords.password_hash
        user_passwords.password_salt
        user_open_ids.email
        oauth2_user_infos.uid
        oauth2_user_infos.email
        user_associated_accounts.provider_uid
        user_associated_accounts.info
        user_associated_accounts.credentials
        user_associated_accounts.extra
        single_sign_on_records.external_email
        single_sign_on_records.external_id
      ]
    end

    def self.schema
      # No need to expire this, because the server processes get restarted on upgrade
      # refer user to http://www.postgresql.org/docs/9.3/static/datatype.html
      @schema ||=
        begin
          results = DB.query_hash <<~SQL
            select
              c.column_name column_name,
              c.data_type data_type,
              c.character_maximum_length character_maximum_length,
              c.is_nullable is_nullable,
              c.column_default column_default,
              c.table_name table_name,
              pgd.description column_desc
            from INFORMATION_SCHEMA.COLUMNS c
            inner join pg_catalog.pg_statio_all_tables st on (c.table_schema = st.schemaname and c.table_name = st.relname)
            left outer join pg_catalog.pg_description pgd on (pgd.objoid = st.relid and pgd.objsubid = c.ordinal_position)
            where c.table_schema = 'public'
            ORDER BY c.table_name, c.ordinal_position
          SQL

          by_table = {}
          # Massage the results into a nicer form
          results.each do |hash|
            full_col_name = "#{hash["table_name"]}.#{hash["column_name"]}"

            if hash["is_nullable"] == "YES"
              hash["is_nullable"] = true
            else
              hash.delete("is_nullable")
            end
            clen = hash.delete "character_maximum_length"
            dt = hash["data_type"]
            if hash["column_name"] == "id"
              hash["data_type"] = "serial"
              hash["primary"] = true
            elsif dt == "character varying"
              hash["data_type"] = "varchar(#{clen.to_i})"
            elsif dt == "timestamp without time zone"
              hash["data_type"] = "timestamp"
            elsif dt == "double precision"
              hash["data_type"] = "double"
            end
            default = hash["column_default"]
            if default.nil? || default =~ /^nextval\(/
              hash.delete "column_default"
            elsif default =~ /^'(.*)'::(character varying|text)/
              hash["column_default"] = $1
            end
            hash.delete("column_desc") unless hash["column_desc"]

            hash["sensitive"] = true if sensitive_column_names.include? full_col_name
            hash["enum"] = enum_info[full_col_name] if enum_info.include? full_col_name
            if denormalized_columns.include? full_col_name
              hash["denormal"] = denormalized_columns[full_col_name]
            end
            fkey = fkey_info(hash["table_name"], hash["column_name"])
            hash["fkey_info"] = fkey if fkey

            table_name = hash.delete("table_name")
            by_table[table_name] ||= []
            by_table[table_name] << hash
          end

          # this works for now, but no big loss if the tables aren't quite sorted
          favored_order = %w[
            posts
            topics
            users
            categories
            badges
            groups
            notifications
            post_actions
            site_settings
          ]
          sorted_by_table = {}
          favored_order.each { |tbl| sorted_by_table[tbl] = by_table[tbl] }
          by_table.keys.sort.each do |tbl|
            next if favored_order.include? tbl
            sorted_by_table[tbl] = by_table[tbl]
          end
          sorted_by_table
        end
    end

    def self.enums
      return @enums if @enums

      @enums = {
        "application_requests.req_type": ApplicationRequest.req_types,
        "badges.badge_type_id": Enum.new(:gold, :silver, :bronze, start: 1),
        "bookmarks.auto_delete_preference": Bookmark.auto_delete_preferences,
        "category_groups.permission_type": CategoryGroup.permission_types,
        "category_users.notification_level": CategoryUser.notification_levels,
        "directory_items.period_type": DirectoryItem.period_types,
        "email_change_requests.change_state": EmailChangeRequest.states,
        "groups.id": Group::AUTO_GROUPS,
        "groups.mentionable_level": Group::ALIAS_LEVELS,
        "groups.messageable_level": Group::ALIAS_LEVELS,
        "groups.members_visibility_level": Group.visibility_levels,
        "groups.visibility_level": Group.visibility_levels,
        "groups.default_notification_level": GroupUser.notification_levels,
        "group_histories.action": GroupHistory.actions,
        "group_users.notification_level": GroupUser.notification_levels,
        "invites.emailed_status": Invite.emailed_status_types,
        "notifications.notification_type": Notification.types,
        "polls.results": Poll.results,
        "polls.status": Poll.statuses,
        "polls.type": Poll.types,
        "polls.visibility": Poll.visibilities,
        "post_action_types.id": PostActionType.types,
        "post_actions.post_action_type_id": PostActionType.types,
        "posts.cook_method": Post.cook_methods,
        "posts.hidden_reason_id": Post.hidden_reasons,
        "posts.post_type": Post.types,
        "reviewables.status": Reviewable.statuses,
        "reviewable_histories.reviewable_history_type": ReviewableHistory.types,
        "reviewable_scores.status": ReviewableScore.statuses,
        "screened_emails.action_type": ScreenedEmail.actions,
        "screened_ip_addresses.action_type": ScreenedIpAddress.actions,
        "screened_urls.action_type": ScreenedUrl.actions,
        "search_logs.search_result_type": SearchLog.search_result_types,
        "search_logs.search_type": SearchLog.search_types,
        "site_settings.data_type": SiteSetting.types,
        "skipped_email_logs.reason_type": SkippedEmailLog.reason_types,
        "tag_group_permissions.permission_type": TagGroupPermission.permission_types,
        "theme_fields.type_id": ThemeField.types,
        "theme_settings.data_type": ThemeSetting.types,
        "topic_timers.status_type": TopicTimer.types,
        "topic_users.notification_level": TopicUser.notification_levels,
        "topic_users.notifications_reason_id": TopicUser.notification_reasons,
        "uploads.verification_status": Upload.verification_statuses,
        "user_actions.action_type": UserAction.types,
        "user_histories.action": UserHistory.actions,
        "user_options.email_previous_replies": UserOption.previous_replies_type,
        "user_options.like_notification_frequency": UserOption.like_notification_frequency_type,
        "user_options.text_size_key": UserOption.text_sizes,
        "user_options.title_count_mode_key": UserOption.title_count_modes,
        "user_options.email_level": UserOption.email_level_types,
        "user_options.email_messages_level": UserOption.email_level_types,
        "user_second_factors.method": UserSecondFactor.methods,
        "user_security_keys.factor_type": UserSecurityKey.factor_types,
        "users.trust_level": TrustLevel.levels,
        "watched_words.action": WatchedWord.actions,
        "web_hooks.content_type": WebHook.content_types,
        "web_hooks.last_delivery_status": WebHook.last_delivery_statuses,
      }.with_indifferent_access

      # QueuedPost is removed in recent Discourse releases
      @enums["queued_posts.state"] = QueuedPost.states if defined?(QueuedPost)

      @enums
    end

    def self.enum_info
      @enum_info ||=
        begin
          enum_info = {}
          enums.map do |key, enum|
            # https://stackoverflow.com/questions/10874356/reverse-a-hash-in-ruby
            enum_info[key] = Hash[enum.to_a.map(&:reverse)]
          end
          enum_info
        end
    end

    def self.fkey_info(table, column)
      full_name = "#{table}.#{column}"

      if fkey_defaults[column]
        fkey_defaults[column]
      elsif column =~ /_by_id$/ || column =~ /_user_id$/
        :users
      elsif foreign_keys[full_name]
        foreign_keys[full_name]
      else
        nil
      end
    end

    def self.foreign_keys
      @fkey_columns ||= {
        "posts.last_editor_id": :users,
        "posts.version": :"post_revisions.number",
        "topics.featured_user1_id": :users,
        "topics.featured_user2_id": :users,
        "topics.featured_user3_id": :users,
        "topics.featured_user4_id": :users,
        "users.seen_notification_id": :notifications,
        "users.uploaded_avatar_id": :uploads,
        "users.primary_group_id": :groups,
        "categories.latest_post_id": :posts,
        "categories.latest_topic_id": :topics,
        "categories.parent_category_id": :categories,
        "badges.badge_grouping_id": :badge_groupings,
        "post_actions.related_post_id": :posts,
        "color_scheme_colors.color_scheme_id": :color_schemes,
        "incoming_links.incoming_referer_id": :incoming_referers,
        "incoming_referers.incoming_domain_id": :incoming_domains,
        "post_replies.reply_post_id": :posts,
        "quoted_posts.quoted_post_id": :posts,
        "topic_link_clicks.topic_link_id": :topic_links,
        "topic_links.link_topic_id": :topics,
        "topic_links.link_post_id": :posts,
        "user_actions.target_topic_id": :topics,
        "user_actions.target_post_id": :posts,
        "user_avatars.custom_upload_id": :uploads,
        "user_avatars.gravatar_upload_id": :uploads,
        "user_badges.notification_id": :notifications,
      }.with_indifferent_access
    end

    def self.fkey_defaults
      @fkey_defaults ||= {
        user_id: :users,
        # :*_by_id    => :users,
        # :*_user_id  => :users,
        category_id: :categories,
        group_id: :groups,
        post_id: :posts,
        post_action_id: :post_actions,
        topic_id: :topics,
        upload_id: :uploads,
      }.with_indifferent_access
    end

    def self.denormalized_columns
      {
        "posts.reply_count": :post_replies,
        "posts.quote_count": :quoted_posts,
        "posts.incoming_link_count": :topic_links,
        "posts.word_count": :posts,
        "posts.avg_time": :post_timings,
        "posts.reads": :post_timings,
        "posts.like_score": :post_actions,
        "posts.like_count": :post_actions,
        "posts.bookmark_count": :post_actions,
        "posts.vote_count": :post_actions,
        "posts.off_topic_count": :post_actions,
        "posts.notify_moderators_count": :post_actions,
        "posts.spam_count": :post_actions,
        "posts.illegal_count": :post_actions,
        "posts.inappropriate_count": :post_actions,
        "posts.notify_user_count": :post_actions,
        "topics.views": :topic_views,
        "topics.posts_count": :posts,
        "topics.reply_count": :posts,
        "topics.incoming_link_count": :topic_links,
        "topics.moderator_posts_count": :posts,
        "topics.participant_count": :posts,
        "topics.word_count": :posts,
        "topics.last_posted_at": :posts,
        "topics.last_post_user_idt": :posts,
        "topics.avg_time": :post_timings,
        "topics.highest_post_number": :posts,
        "topics.image_url": :posts,
        "topics.excerpt": :posts,
        "topics.like_count": :post_actions,
        "topics.bookmark_count": :post_actions,
        "topics.vote_count": :post_actions,
        "topics.off_topic_count": :post_actions,
        "topics.notify_moderators_count": :post_actions,
        "topics.spam_count": :post_actions,
        "topics.illegal_count": :post_actions,
        "topics.inappropriate_count": :post_actions,
        "topics.notify_user_count": :post_actions,
        "categories.topic_count": :topics,
        "categories.post_count": :posts,
        "categories.latest_post_id": :posts,
        "categories.latest_topic_id": :topics,
        "categories.description": :posts,
        "categories.read_restricted": :category_groups,
        "categories.topics_year": :topics,
        "categories.topics_month": :topics,
        "categories.topics_week": :topics,
        "categories.topics_day": :topics,
        "categories.posts_year": :posts,
        "categories.posts_month": :posts,
        "categories.posts_week": :posts,
        "categories.posts_day": :posts,
        "badges.grant_count": :user_badges,
        "groups.user_count": :group_users,
        "directory_items.likes_received": :post_actions,
        "directory_items.likes_given": :post_actions,
        "directory_items.topics_entered": :user_stats,
        "directory_items.days_visited": :user_stats,
        "directory_items.posts_read": :user_stats,
        "directory_items.topic_count": :topics,
        "directory_items.post_count": :posts,
        "post_search_data.search_data": :posts,
        "top_topics.yearly_posts_count": :posts,
        "top_topics.monthly_posts_count": :posts,
        "top_topics.weekly_posts_count": :posts,
        "top_topics.daily_posts_count": :posts,
        "top_topics.yearly_views_count": :topic_views,
        "top_topics.monthly_views_count": :topic_views,
        "top_topics.weekly_views_count": :topic_views,
        "top_topics.daily_views_count": :topic_views,
        "top_topics.yearly_likes_count": :post_actions,
        "top_topics.monthly_likes_count": :post_actions,
        "top_topics.weekly_likes_count": :post_actions,
        "top_topics.daily_likes_count": :post_actions,
        "top_topics.yearly_op_likes_count": :post_actions,
        "top_topics.monthly_op_likes_count": :post_actions,
        "top_topics.weekly_op_likes_count": :post_actions,
        "top_topics.daily_op_likes_count": :post_actions,
        "top_topics.all_score": :posts,
        "top_topics.yearly_score": :posts,
        "top_topics.monthly_score": :posts,
        "top_topics.weekly_score": :posts,
        "top_topics.daily_score": :posts,
        "topic_links.clicks": :topic_link_clicks,
        "topic_search_data.search_data": :topics,
        "topic_users.liked": :post_actions,
        "topic_users.bookmarked": :post_actions,
        "user_stats.posts_read_count": :post_timings,
        "user_stats.topic_reply_count": :posts,
        "user_stats.first_post_created_at": :posts,
        "user_stats.post_count": :posts,
        "user_stats.topic_count": :topics,
        "user_stats.likes_given": :post_actions,
        "user_stats.likes_received": :post_actions,
        "user_search_data.search_data": :user_profiles,
        "users.last_posted_at": :posts,
        "users.previous_visit_at": :user_visits,
      }.with_indifferent_access
    end
  end
end
