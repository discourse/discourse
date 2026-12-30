# frozen_string_literal: true

module NestedReplies
  class TreeLoader
    PRELOAD_DEPTH = 3
    ROOTS_PER_PAGE = 20
    CHILDREN_PER_PAGE = 50
    PRELOAD_CHILDREN_PER_PARENT = 3
    HOT_PRELOAD_POST_BUDGET = 60
    HOT_PRELOAD_PER_ROOT_BUDGET = 15
    SIBLINGS_PER_ANCESTOR = 5
    MAX_DELETED_REPLY_DEPTH = 500

    POST_INCLUDES = [
      { user: %i[primary_group flair_group uploaded_avatar] },
      :reply_to_user,
      :deleted_by,
      :incoming_email,
      :image_upload,
    ].freeze

    attr_reader :topic, :guardian

    def initialize(topic:, guardian:)
      @topic = topic
      @guardian = guardian
    end

    def visible_post_types
      @visible_post_types ||=
        begin
          types = [Post.types[:regular], Post.types[:moderator_action]]
          types << Post.types[:whisper] if guardian.user&.whisperer?
          types
        end
    end

    def op_post
      @op_post ||= load_posts_for_tree(apply_visibility(topic.posts.where(post_number: 1))).first
    end

    def root_posts_scope(sort)
      scope = root_posts_base_scope
      apply_sort(scope, sort)
    end

    def total_root_count
      root_posts_base_scope.count
    end

    def root_posts_base_scope
      scope =
        topic
          .posts
          .where("posts.reply_to_post_number IS NULL OR posts.reply_to_post_number = 1")
          .where(post_number: 2..) # exclude OP itself
      apply_root_visibility(scope)
    end

    def apply_root_visibility(scope)
      scope = apply_visibility(scope)
      return scope if guardian.is_staff?

      # A deleted root is only worth a placeholder while a live reply remains somewhere
      # below it. Keep this lookup correlated so the topic/reply index bounds each step,
      # only descend through deleted replies, and let EXISTS stop at the first live one.
      visible_replies = ->(from) do
        apply_visibility(
          Post.unscoped.from(from),
          posts_table: "child_posts",
          apply_viewer_source: false,
        ).where("child_posts.post_number > 1")
      end

      direct_replies =
        visible_replies
          .call("#{viewer_posts_source} child_posts")
          .where("child_posts.topic_id = posts.topic_id")
          .where("child_posts.reply_to_post_number = posts.post_number")
          .select("child_posts.post_number, child_posts.deleted_at, 1 AS depth")

      deeper_replies =
        visible_replies
          .call("deleted_replies")
          .joins(<<~SQL)
            JOIN #{viewer_posts_source} child_posts
              ON child_posts.topic_id = posts.topic_id
             AND child_posts.reply_to_post_number = deleted_replies.post_number
          SQL
          .where("deleted_replies.deleted_at IS NOT NULL")
          .where("deleted_replies.depth < ?", MAX_DELETED_REPLY_DEPTH)
          .select("child_posts.post_number, child_posts.deleted_at, deleted_replies.depth + 1")

      live_descendant = <<~SQL
        EXISTS (
          WITH RECURSIVE deleted_replies AS (
            #{direct_replies.to_sql}
            UNION ALL
            #{deeper_replies.to_sql}
          )
          SELECT 1 FROM deleted_replies WHERE deleted_replies.deleted_at IS NULL
        )
      SQL

      if guardian.in_own_content_deletion_group?
        scope.where(
          "posts.deleted_at IS NULL OR (posts.user_id = ? AND posts.deleted_by_id = ?) OR #{live_descendant}",
          guardian.user.id,
          guardian.user.id,
        )
      else
        scope.where("posts.deleted_at IS NULL OR #{live_descendant}")
      end
    end

    def apply_sort(scope, sort)
      NestedReplies::Sort.apply(scope, effective_sort(sort))
    end

    def effective_sort(sort)
      @effective_sorts ||= {}
      @effective_sorts[sort] ||= HotScoreCache.effective_sort(topic, sort, requester: guardian.user)
    end

    def promote_pinned_roots(roots, pinned_post_ids)
      return roots if pinned_post_ids.blank?

      pinned_in_page = []
      pinned_missing_ids = []

      pinned_post_ids.each do |pid|
        idx = roots.index { |p| p.id == pid }
        if idx
          if roots[idx].deleted_at.nil? || !guardian.is_staff?
            pinned_in_page << roots.delete_at(idx)
          end
        else
          pinned_missing_ids << pid
        end
      end

      if pinned_missing_ids.present?
        fetched =
          load_posts_for_tree(
            apply_root_visibility(topic.posts.where(id: pinned_missing_ids)),
          ).index_by(&:id)
        pinned_missing_ids.each do |pid|
          post = fetched[pid]
          pinned_in_page << post if post && (post.deleted_at.nil? || !guardian.is_staff?)
        end
      end

      pinned_in_page + roots
    end

    def load_posts_for_tree(scope)
      scope = apply_viewer_post_source(scope)
      scope = scope.includes(*POST_INCLUDES)
      scope = scope.includes(:localizations) if SiteSetting.content_localization_enabled
      scope = scope.includes({ user: :user_status }) if SiteSetting.enable_user_status
      scope
    end

    # Immediately withdrawn replies are invisible to other readers, but
    # their surviving descendants retain their nearest visible ancestor.
    def withdrawn_parent_map
      @withdrawn_parent_map ||=
        if guardian.is_staff?
          {}
        else
          scope =
            topic
              .posts
              .with_deleted
              .where.not(deleted_at: nil)
              .where.not(post_number: 1)
              .where("posts.user_id = posts.deleted_by_id")
              .where(
                id:
                  PostCustomField.where(name: PostDestroyer::IMMEDIATELY_WITHDRAWN).select(
                    :post_id,
                  ),
              )

          if guardian.in_own_content_deletion_group?
            scope = scope.where.not(user_id: guardian.user.id)
          end

          parents = scope.pluck(:post_number, :reply_to_post_number).to_h

          resolve_withdrawn_parents(parents)
        end
    end

    def resolve_withdrawn_parents(parents)
      resolved = {}

      parents.each_key do |number|
        next if resolved.key?(number)

        path = Set.new
        parent = number

        # Resolve each withdrawn ancestor only once, including cycles.
        while parents.key?(parent) && !resolved.key?(parent)
          unless path.add?(parent)
            parent = nil
            break
          end

          parent = parents[parent]
        end

        parent = resolved[parent] if resolved.key?(parent)

        # Every node visited on this path shares the resolved ancestor.
        path.each { |visited| resolved[visited] = parent }
      end

      resolved
    end

    def viewer_posts_source
      @viewer_posts_source ||=
        begin
          parents = withdrawn_parent_map

          if parents.empty?
            "posts"
          else
            cases =
              parents
                .map do |number, parent|
                  "WHEN #{number.to_i} THEN #{parent.nil? ? "NULL" : parent.to_i}"
                end
                .join(" ")

            columns =
              Post
                .column_names
                .map do |column|
                  if column == "reply_to_post_number"
                    "CASE posts.reply_to_post_number #{cases} ELSE posts.reply_to_post_number END AS reply_to_post_number"
                  else
                    "posts.#{Post.connection.quote_column_name(column)}"
                  end
                end
                .join(", ")

            "(SELECT #{columns} FROM posts WHERE posts.topic_id = #{topic.id.to_i} AND posts.post_number NOT IN (#{parents.keys.map(&:to_i).join(", ")}))"
          end
        end
    end

    def apply_viewer_post_source(scope, posts_table: "posts")
      source = viewer_posts_source
      source == "posts" ? scope : scope.from("#{source} #{posts_table}")
    end

    def apply_visibility(scope, posts_table: "posts", apply_viewer_source: true)
      scope = apply_viewer_post_source(scope, posts_table: posts_table) if apply_viewer_source
      scope = scope.unscope(where: :deleted_at)
      scope = scope.where("#{posts_table}.post_type IN (?)", visible_post_types)
      if guardian.user&.whisperer?
        scope =
          scope.where(
            "#{posts_table}.post_type != :whisper OR #{posts_table}.action_code IS NULL OR " \
              "#{posts_table}.action_code = ''",
            whisper: Post.types[:whisper],
          )
      end
      scope
    end

    def batch_preload_tree(starting_posts, sort, max_depth:, starting_depth: 0)
      sort = effective_sort(sort)
      if sort == "hot"
        tree_data = batch_preload_hot_tree(starting_posts, max_depth: max_depth)
        flatten_capped_boundary(tree_data, starting_posts, sort, starting_depth: starting_depth)
      else
        batch_preload_sorted_tree(
          starting_posts,
          sort,
          max_depth: max_depth,
          starting_depth: starting_depth,
        )
      end
    end

    def batch_preload_sorted_tree(starting_posts, sort, max_depth:, starting_depth: 0)
      effective_max_depth = [max_depth, configured_max_depth].min
      if starting_posts.empty? || effective_max_depth <= 0
        return { children_map: {}, all_posts: starting_posts.dup }
      end

      # Levels below the cap are replaced by flat descendants, so never fetch them directly.
      boundary_depth = capped_boundary_depth(starting_depth)
      flatten_at_boundary = boundary_depth && boundary_depth < effective_max_depth
      direct_levels = flatten_at_boundary ? boundary_depth : effective_max_depth

      ids_by_parent = {}
      parent_numbers = starting_posts.map(&:post_number).uniq

      direct_levels.times do
        break if parent_numbers.empty?

        rows_by_parent = sorted_child_rows_by_parent(parent_numbers, sort)
        break if rows_by_parent.empty?

        parent_numbers = []
        rows_by_parent.each do |parent_number, child_rows|
          ids_by_parent[parent_number] = child_rows.map(&:id)
          parent_numbers.concat(child_rows.map(&:post_number))
        end
        # A reply_to_post_number cycle would otherwise revisit parents.
        parent_numbers = parent_numbers.uniq.reject { |number| ids_by_parent.key?(number) }
      end

      if flatten_at_boundary && parent_numbers.present?
        flat_descendant_rows_by_parent(
          parent_numbers,
          sort: sort,
          limit: PRELOAD_CHILDREN_PER_PARENT,
        ).each { |parent_number, rows| ids_by_parent[parent_number] = rows.map(&:id) }
      end

      posts_by_id = hydrate_tree_posts(ids_by_parent.values.flatten, known_posts: starting_posts)
      children_map =
        ids_by_parent.transform_values { |child_ids| child_ids.filter_map { |id| posts_by_id[id] } }

      { children_map: children_map, all_posts: reachable_tree_posts(starting_posts, children_map) }
    end

    def sorted_child_rows_by_parent(parent_numbers, sort)
      DB.query(
        <<~SQL,
            SELECT ranked.id, ranked.post_number, ranked.reply_to_post_number FROM (
              SELECT posts.id,
                     posts.post_number,
                     posts.reply_to_post_number,
                     ROW_NUMBER() OVER (
                       PARTITION BY posts.reply_to_post_number
                       ORDER BY #{NestedReplies::Sort.sql_order_expression(sort)}
                     ) AS rn
              FROM #{viewer_posts_source} posts
              #{NestedReplies::Sort.sql_join_clause(sort)}
              WHERE posts.topic_id = :topic_id
                AND posts.reply_to_post_number IN (:parent_numbers)
                AND posts.post_type IN (:post_types)
                AND posts.post_number > 1
            ) ranked
            WHERE rn <= :limit
            ORDER BY ranked.reply_to_post_number, ranked.rn
          SQL
        topic_id: topic.id,
        parent_numbers: parent_numbers,
        limit: PRELOAD_CHILDREN_PER_PARENT,
        post_types: visible_post_types,
      ).group_by(&:reply_to_post_number)
    end

    def batch_preload_hot_tree(starting_posts, max_depth:)
      all_posts = starting_posts.dup
      children_map = {}
      max_preload_depth = [max_depth, configured_max_depth, PRELOAD_DEPTH].min
      visible_starting_posts =
        starting_posts.select do |post|
          visible_post_types.include?(post.post_type) &&
            (post.post_type != Post.types[:whisper] || post.action_code.blank?)
        end

      if visible_starting_posts.empty? || max_preload_depth <= 0 || HOT_PRELOAD_POST_BUDGET <= 0 ||
           HOT_PRELOAD_PER_ROOT_BUDGET <= 0 || PRELOAD_CHILDREN_PER_PARENT <= 0
        return { children_map: children_map, all_posts: all_posts }
      end

      # Discover only the three-wide, three-deep score frontier; hydrate posts after the global
      # and per-root budgets choose which branches should arrive expanded.
      candidate_rows = hot_preload_candidate_rows(visible_starting_posts, max_preload_depth)
      root_rows = candidate_rows.select { |row| row.depth.zero? }.index_by(&:post_number)
      rows_by_parent =
        candidate_rows.select { |row| row.depth.positive? }.group_by(&:reply_to_post_number)
      candidates =
        visible_starting_posts.filter_map do |post|
          row = root_rows[post.post_number]
          next if row.blank?

          {
            post_number: post.post_number,
            branch_post_number: post.post_number,
            depth: 0,
            priority: hot_preload_priority(row.thread_hot_score, 0),
            thread_hot_score: row.thread_hot_score.to_f,
            hot_score: row.hot_score.to_f,
          }
        end

      preloaded_count = 0
      branch_preloaded_counts = Hash.new(0)
      selected_rows_by_parent = {}

      while candidates.present? && preloaded_count < HOT_PRELOAD_POST_BUDGET
        candidates.sort_by! do |candidate|
          [
            -candidate[:priority],
            -candidate[:thread_hot_score],
            -candidate[:hot_score],
            candidate[:post_number],
          ]
        end

        candidate = candidates.shift
        parent_post_number = candidate[:post_number]
        branch_post_number = candidate[:branch_post_number]

        next if candidate[:depth] >= max_preload_depth
        next if selected_rows_by_parent.key?(parent_post_number)
        next if branch_preloaded_counts[branch_post_number] >= HOT_PRELOAD_PER_ROOT_BUDGET

        remaining_total_budget = HOT_PRELOAD_POST_BUDGET - preloaded_count
        remaining_branch_budget =
          HOT_PRELOAD_PER_ROOT_BUDGET - branch_preloaded_counts[branch_post_number]
        limit = [PRELOAD_CHILDREN_PER_PARENT, remaining_total_budget, remaining_branch_budget].min
        next if limit <= 0

        child_rows = rows_by_parent.fetch(parent_post_number, []).first(limit)
        next if child_rows.empty?

        selected_rows_by_parent[parent_post_number] = child_rows
        preloaded_count += child_rows.size
        branch_preloaded_counts[branch_post_number] += child_rows.size

        child_depth = candidate[:depth] + 1
        next if child_depth >= max_preload_depth

        child_rows.each do |child|
          candidates << {
            post_number: child.post_number,
            branch_post_number: branch_post_number,
            depth: child_depth,
            priority: hot_preload_priority(child.thread_hot_score, child_depth),
            thread_hot_score: child.thread_hot_score.to_f,
            hot_score: child.hot_score.to_f,
          }
        end
      end

      selected_ids = selected_rows_by_parent.values.flatten.map(&:id).uniq
      posts_by_id = hydrate_tree_posts(selected_ids)

      selected_rows_by_parent.each do |selected_parent_post_number, rows|
        children_map[selected_parent_post_number] = rows.filter_map { |row| posts_by_id[row.id] }
      end
      all_posts.concat(selected_ids.filter_map { |post_id| posts_by_id[post_id] })

      { children_map: children_map, all_posts: all_posts }
    end

    def hot_preload_candidate_rows(starting_posts, max_depth)
      parents = withdrawn_parent_map

      parent_cases =
        parents
          .group_by { |_, parent| parent }
          .filter_map do |parent, entries|
            next if parent.nil?

            numbers = [parent, *entries.map(&:first)].map(&:to_i)
            "WHEN #{parent.to_i} THEN ARRAY[#{numbers.join(", ")}]"
          end
          .join(" ")

      parent_filter =
        if parent_cases.empty?
          "posts.reply_to_post_number = preload_tree.post_number"
        else
          "posts.reply_to_post_number = ANY(CASE preload_tree.post_number #{parent_cases} ELSE ARRAY[preload_tree.post_number] END)"
        end

      withdrawn_filter =
        if parents.present?
          "AND posts.post_number NOT IN (#{parents.keys.map(&:to_i).join(", ")})"
        end

      thread_hot_score = NestedReplies::Sort.hot_score_expression("posts", :thread_hot_score)
      hot_score = NestedReplies::Sort.hot_score_expression("posts", :hot_score)

      DB.query(
        <<~SQL,
          WITH RECURSIVE preload_tree (
            id,
            post_number,
            reply_to_post_number,
            depth,
            path,
            thread_hot_score,
            hot_score
          ) AS (
            SELECT posts.id,
                   posts.post_number,
                   posts.reply_to_post_number,
                   0,
                   ARRAY[posts.post_number]::integer[],
                   #{thread_hot_score},
                   #{hot_score}
            FROM #{viewer_posts_source} posts
            #{NestedReplies::Sort.hot_score_join_sql}
            WHERE posts.topic_id = :topic_id
              AND posts.id IN (:starting_post_ids)
              AND posts.post_type IN (:post_types)
              AND (
                posts.post_type != :whisper_post_type
                OR posts.action_code IS NULL
                OR posts.action_code = ''
              )

            UNION ALL

            SELECT children.id,
                   children.post_number,
                   children.reply_to_post_number,
                   preload_tree.depth + 1,
                   preload_tree.path || children.post_number,
                   children.thread_hot_score,
                   children.hot_score
            FROM preload_tree
            CROSS JOIN LATERAL (
              SELECT posts.id,
                     posts.post_number,
                     preload_tree.post_number AS reply_to_post_number,
                     #{thread_hot_score} AS thread_hot_score,
                     #{hot_score} AS hot_score
              FROM posts
              #{NestedReplies::Sort.hot_score_join_sql}
              WHERE posts.topic_id = :topic_id
                AND #{parent_filter}
                #{withdrawn_filter}
                AND posts.post_number > 1
                AND posts.post_type IN (:post_types)
                AND (
                  posts.post_type != :whisper_post_type
                  OR posts.action_code IS NULL
                  OR posts.action_code = ''
                )
                AND NOT posts.post_number = ANY(preload_tree.path)
              ORDER BY #{NestedReplies::Sort.sql_order_expression("hot")}
              LIMIT :children_per_parent
            ) children
            WHERE preload_tree.depth < :max_depth
          )
          SELECT id,
                 post_number,
                 reply_to_post_number,
                 depth,
                 thread_hot_score,
                 hot_score
          FROM preload_tree
          ORDER BY reply_to_post_number,
                   thread_hot_score DESC,
                   hot_score DESC,
                   post_number ASC
        SQL
        topic_id: topic.id,
        starting_post_ids: starting_posts.map(&:id),
        post_types: visible_post_types,
        whisper_post_type: Post.types[:whisper],
        children_per_parent: PRELOAD_CHILDREN_PER_PARENT,
        max_depth: max_depth,
      )
    end

    def hot_preload_priority(thread_hot_score, depth)
      thread_hot_score.to_f - SiteSetting.nested_replies_hot_preload_depth_penalty * depth
    end

    def batch_load_siblings(ancestors, sort)
      sort = effective_sort(sort)
      root_ancestors, child_ancestors = ancestors.partition { |a| a.reply_to_post_number.nil? }

      siblings_map = {}

      if child_ancestors.present?
        parent_numbers = child_ancestors.map(&:reply_to_post_number).uniq

        order_expr = NestedReplies::Sort.sql_order_expression(sort)
        join_sql = NestedReplies::Sort.sql_join_clause(sort)

        visibility_conditions = +"posts.post_type IN (:post_types) AND posts.post_number > 1"
        sql_params = {
          topic_id: topic.id,
          parent_numbers: parent_numbers,
          limit: SIBLINGS_PER_ANCESTOR,
          post_types: visible_post_types,
        }

        sibling_ids = DB.query_single(<<~SQL, **sql_params)
            SELECT ranked.id FROM (
              SELECT posts.id, posts.reply_to_post_number,
                     ROW_NUMBER() OVER (
                       PARTITION BY posts.reply_to_post_number
                       ORDER BY #{order_expr}
                     ) AS rn
              FROM #{viewer_posts_source} posts
              #{join_sql}
              WHERE posts.topic_id = :topic_id
                AND posts.reply_to_post_number IN (:parent_numbers)
                AND #{visibility_conditions}
            ) ranked
            WHERE rn <= :limit
            ORDER BY ranked.reply_to_post_number, ranked.rn
          SQL

        if sibling_ids.present?
          loaded_siblings =
            load_posts_for_tree(topic.posts.with_deleted.where(id: sibling_ids)).to_a
          sibling_positions = sibling_ids.each_with_index.to_h
          grouped = loaded_siblings.group_by(&:reply_to_post_number)

          grouped.transform_values! do |posts|
            posts.sort_by { |post| sibling_positions.fetch(post.id) }
          end

          child_ancestors.each do |ancestor|
            siblings_map[ancestor.post_number] = grouped[ancestor.reply_to_post_number] || []
          end
        end
      end

      if root_ancestors.present?
        root_siblings =
          load_posts_for_tree(root_posts_scope(sort).limit(SIBLINGS_PER_ANCESTOR)).to_a
        root_ancestors.each { |ancestor| siblings_map[ancestor.post_number] = root_siblings }
      end

      siblings_map
    end

    def flat_descendants_scope(parent_post_number, sort:, offset: 0, limit: CHILDREN_PER_PAGE)
      sort = effective_sort(sort)
      descendant_post_numbers =
        flat_descendant_post_numbers_by_parent(
          [parent_post_number],
          sort: sort,
          offset: offset,
          limit: limit,
        ).fetch(parent_post_number, [])

      scope =
        topic.posts.with_deleted.where(post_number: descendant_post_numbers).where(post_number: 2..)
      NestedReplies::Sort.apply(scope, sort)
    end

    def flat_descendant_post_numbers_by_parent(parent_post_numbers, sort:, offset: 0, limit:)
      flat_descendant_rows_by_parent(
        parent_post_numbers,
        sort: sort,
        offset: offset,
        limit: limit,
      ).transform_values { |parent_rows| parent_rows.map(&:post_number) }
    end

    def flat_descendant_rows_by_parent(parent_post_numbers, sort:, offset: 0, limit:)
      return {} if parent_post_numbers.empty?

      sort = effective_sort(sort)
      order_expr = NestedReplies::Sort.sql_order_expression(sort, posts_table: "posts")
      join_sql = NestedReplies::Sort.sql_join_clause(sort, posts_table: "posts")

      rows =
        DB.query(
          <<~SQL,
            WITH RECURSIVE descendants AS (
              SELECT children.reply_to_post_number AS root_post_number,
                     children.id,
                     children.post_number,
                     1 AS depth
              FROM #{viewer_posts_source} children
              WHERE children.topic_id = :topic_id
                AND children.reply_to_post_number IN (:parent_post_numbers)
                AND children.post_number > 1

              UNION ALL

              SELECT descendants.root_post_number,
                     children.id,
                     children.post_number,
                     descendants.depth + 1
              FROM descendants
              JOIN #{viewer_posts_source} children
                ON children.topic_id = :topic_id
               AND children.reply_to_post_number = descendants.post_number
              WHERE children.post_number > 1
                AND descendants.depth < :max_cte_depth
            ), ranked AS (
              SELECT descendants.root_post_number,
                     posts.id,
                     posts.post_number,
                     ROW_NUMBER() OVER (
                       PARTITION BY descendants.root_post_number
                       ORDER BY #{order_expr}
                     ) AS row_number
              FROM descendants
              JOIN #{viewer_posts_source} posts
                ON posts.id = descendants.id
              #{join_sql}
              WHERE posts.post_type IN (:post_types)
            )
            SELECT root_post_number, id, post_number
            FROM ranked
            WHERE row_number > :offset
              AND row_number <= :offset + :limit
            ORDER BY root_post_number, row_number
          SQL
          topic_id: topic.id,
          parent_post_numbers: parent_post_numbers,
          post_types: visible_post_types,
          offset: offset,
          limit: limit,
          max_cte_depth: 500,
        )

      rows.group_by(&:root_post_number)
    end

    def configured_max_depth
      SiteSetting.nested_replies_max_depth
    end

    def flatten_capped_boundary(tree_data, starting_posts, sort, starting_depth:)
      boundary_depth = capped_boundary_depth(starting_depth)
      return tree_data if boundary_depth.nil?

      boundary_parents = starting_posts
      boundary_depth.times do
        boundary_parents =
          boundary_parents.flat_map { |post| tree_data[:children_map].fetch(post.post_number, []) }
        return tree_data if boundary_parents.empty?
      end
      # Only branches the hot budget preloaded get flattened. Unlike the sorted path, a missing
      # children_map entry here can mean "over budget", not just "no visible direct replies".
      # Non-destructive: at boundary_depth 0 this is still the caller's own array.
      boundary_parents =
        boundary_parents.select { |post| tree_data[:children_map].key?(post.post_number) }
      return tree_data if boundary_parents.empty?

      descendant_rows_by_parent =
        flat_descendant_rows_by_parent(
          boundary_parents.map(&:post_number),
          sort: sort,
          limit: PRELOAD_CHILDREN_PER_PARENT,
        )
      posts_by_id =
        hydrate_tree_posts(
          descendant_rows_by_parent.values.flatten.map(&:id),
          known_posts: tree_data[:all_posts],
        )

      boundary_parents.each do |parent|
        tree_data[:children_map][parent.post_number] = descendant_rows_by_parent
          .fetch(parent.post_number, [])
          .filter_map { |row| posts_by_id[row.id] }
      end

      tree_data[:all_posts] = reachable_tree_posts(starting_posts, tree_data[:children_map])
      tree_data
    end

    # Depth (relative to the starting posts) whose children are replaced by flat descendants.
    def capped_boundary_depth(starting_depth)
      return unless SiteSetting.nested_replies_cap_nesting_depth

      depth = configured_max_depth - starting_depth - 1
      depth if depth >= 0
    end

    def hydrate_tree_posts(post_ids, known_posts: [])
      posts_by_id = known_posts.index_by(&:id)
      missing_ids = post_ids.uniq.reject { |id| posts_by_id.key?(id) }
      if missing_ids.present?
        load_posts_for_tree(topic.posts.with_deleted.where(id: missing_ids)).each do |post|
          posts_by_id[post.id] = post
        end
      end
      posts_by_id
    end

    def reachable_tree_posts(starting_posts, children_map)
      posts = []
      # A reply_to_post_number cycle would otherwise make this walk unbounded.
      seen = Set.new
      pending = starting_posts.dup

      until pending.empty?
        post = pending.shift
        next unless seen.add?(post.post_number)

        posts << post
        pending.concat(children_map.fetch(post.post_number, []))
      end

      posts.uniq(&:id)
    end

    def direct_reply_counts(post_numbers)
      return {} if post_numbers.empty?

      apply_viewer_post_source(topic.posts.with_deleted)
        .where(reply_to_post_number: post_numbers)
        .where(post_type: visible_post_types)
        .group(:reply_to_post_number)
        .count
    end

    def tree_counts(posts)
      reply_counts = direct_reply_counts(posts.map(&:post_number))
      {
        reply_counts: reply_counts,
        descendant_counts: total_descendant_counts(posts, reply_counts: reply_counts),
      }
    end

    def total_descendant_counts(posts, reply_counts: nil)
      return {} if posts.empty?

      post_records = posts.select { |post| post.respond_to?(:post_number) }
      post_ids = posts.map { |post| post.respond_to?(:post_number) ? post.id : post }.compact.uniq

      stat_counts = withdrawn_parent_map.empty? ? cached_total_descendant_counts(post_ids) : {}

      return stat_counts if post_records.empty?

      reply_counts ||= {}
      posts_needing_live_counts =
        post_records.select do |post|
          stat_counts[post.id].nil? ||
            stat_counts[post.id].to_i < reply_counts[post.post_number].to_i
        end

      return stat_counts if posts_needing_live_counts.empty?

      stat_counts.merge(
        live_total_descendant_counts(posts_needing_live_counts),
      ) { |_post_id, stat_count, live_count| [stat_count.to_i, live_count.to_i].max }
    end

    def live_total_descendant_counts(posts)
      return {} if posts.empty?

      post_ids_by_number = posts.index_by(&:post_number).transform_values(&:id)

      rows =
        DB.query(
          <<~SQL,
          WITH RECURSIVE descendants AS (
            SELECT roots.post_number AS root_post_number,
                   child.post_number,
                   child.post_type,
                   1 AS depth
            FROM #{viewer_posts_source} roots
            JOIN #{viewer_posts_source} child
              ON child.topic_id = roots.topic_id
             AND child.reply_to_post_number = roots.post_number
            WHERE roots.topic_id = :topic_id
              AND roots.id IN (:post_ids)
              AND child.post_number > 1
            UNION ALL
            SELECT descendants.root_post_number,
                   child.post_number,
                   child.post_type,
                   descendants.depth + 1
            FROM descendants
            JOIN #{viewer_posts_source} child
              ON child.topic_id = :topic_id
             AND child.reply_to_post_number = descendants.post_number
            WHERE child.post_number > 1
              AND descendants.depth < :max_cte_depth
          )
          SELECT root_post_number, COUNT(*) AS total_descendant_count
          FROM descendants
          WHERE post_type IN (:post_types)
          GROUP BY root_post_number
        SQL
          topic_id: topic.id,
          post_ids: post_ids_by_number.values,
          post_types: visible_post_types,
          max_cte_depth: 500,
        )

      rows.each_with_object({}) do |row, counts|
        post_id = post_ids_by_number[row.root_post_number.to_i]
        counts[post_id] = row.total_descendant_count.to_i if post_id
      end
    end

    def cached_total_descendant_counts(post_ids)
      if guardian.user&.whisperer?
        NestedViewPostStat
          .where(post_id: post_ids.uniq)
          .pluck(:post_id, :total_descendant_count)
          .to_h
      else
        NestedViewPostStat
          .where(post_id: post_ids.uniq)
          .pluck(:post_id, Arel.sql("total_descendant_count - whisper_total_descendant_count"))
          .to_h
      end
    end
  end
end
