# frozen_string_literal: true

module DiscourseSuggestedEdits
  # Shows the whole post once, with every change in place as three variants: its
  # diff, the published blocks and the suggested blocks. Changes that can't be
  # shown independently share one item.
  class FullPostPreview
    ITEM_ATTRIBUTE = "data-suggested-edit-item"
    VARIANT_ATTRIBUTE = "data-suggested-edit-variant"
    CONTAINER_TAGS = %w[ul ol blockquote].freeze
    EXCERPT_LENGTH = 80

    # A run replaces the base blocks from `start` to `finish` under the block at
    # the `parent` path. It inserts when both are the same.
    Run =
      Struct.new(:parent, :start, :finish, :before, :after) do
        def insertion?
          start == finish
        end

        def sort_key
          [*parent, insertion? ? start - 0.5 : start]
        end

        def conflicts_with?(other)
          return same_parent_conflict?(other) if parent == other.parent
          contains?(other) || other.contains?(self)
        end

        def contains?(other)
          depth = parent.size
          other.parent.size > depth && other.parent.first(depth) == parent &&
            (start...finish).cover?(other.parent[depth])
        end

        private

        # Blocks inserted right beside replaced ones are often the rest of the
        # same replacement, so touching is enough for them.
        def same_parent_conflict?(other)
          if insertion? || other.insertion?
            start <= other.finish && other.start <= finish
          else
            start < other.finish && other.start < finish
          end
        end
      end

    Item = Struct.new(:changes, :runs)

    # `runs_for` takes changes and returns the top-level runs of applying them
    # together, or nil when that is too complex to show.
    def initialize(base_blocks:, changes:, runs_for:)
      @base_blocks = base_blocks
      @changes = changes
      @runs_for = runs_for
    end

    # Returns nil when no change could be compared, so there is nothing to place.
    def call
      items = independent_items(@changes.map { |change| build_item([change]) })
      placed, unplaced = items.partition { |item| item.runs.present? }
      return if placed.empty? && unplaced.all? { |item| too_complex?(item) }

      placed.sort_by! { |item| item.runs.first.sort_key }
      unplaced.sort_by! { |item| item.changes.first.position }

      {
        html: document_html(placed, unplaced),
        items: placed.map { |item| placed_details(item) } + unplaced.map { |i| source_details(i) },
      }
    end

    private

    def build_item(changes)
      runs = @runs_for.call(changes)
      Item.new(changes, runs&.flat_map { |run| refine(run) }&.sort_by(&:sort_key))
    rescue ONPDiff::DiffLimitExceeded
      Item.new(changes, nil)
    end

    # Narrows a change inside a list or quote down to the children it affects.
    def refine(run, parent = [])
      before, after = nodes_by_operation(run)
      if before.one? && after.one? && same_container?(before.first, after.first)
        path = [*parent, run[:start]]
        children = [before.first, after.first].map { |node| node.element_children.map(&:to_html) }
        return(BlockDiff.changed_runs(*children).flat_map { |child_run| refine(child_run, path) })
      end

      [Run.new(parent, run[:start], run[:finish], before.map(&:to_html), after.map(&:to_html))]
    end

    def nodes_by_operation(run)
      %i[delete add].map do |operation|
        run[:blocks].filter_map do |html, block_operation|
          Nokogiri::HTML5.fragment(html).element_children.first if block_operation == operation
        end
      end
    end

    def same_container?(before, after)
      CONTAINER_TAGS.include?(before.name) && before.name == after.name &&
        before.to_h == after.to_h &&
        [before, after].all? { |node| node.children.none? { |c| c.text? && c.text.present? } }
    end

    def independent_items(items)
      settled = []

      while (item = items.shift)
        conflicting, items = items.partition { |other| conflict?(item, other) }
        settled_conflicts, settled = settled.partition { |other| conflict?(item, other) }
        conflicting.concat(settled_conflicts)

        if conflicting.empty?
          settled << item
          next
        end

        changes = [item, *conflicting].flat_map(&:changes).sort_by(&:position)
        merged = build_item(changes)
        if merged.runs.present?
          items << merged
        else
          settled.concat(changes.map { |change| Item.new([change], nil) })
        end
      end

      settled
    end

    def conflict?(item, other)
      return false if item.runs.blank? || other.runs.blank?
      item.runs.any? { |run| other.runs.any? { |other_run| run.conflicts_with?(other_run) } }
    end

    def document_html(placed, unplaced)
      document = Nokogiri::HTML5.fragment(@base_blocks.join)
      # Every target is resolved first, as inserting variants shifts the paths.
      targets =
        placed.flat_map.with_index do |item, index|
          item.runs.map do |run|
            parent = run.parent.reduce(document) { |node, child| node.element_children[child] }
            { index:, run:, parent:, blocks: parent.element_children.to_a }
          end
        end

      targets
        .sort_by { |target| target[:run].sort_key }
        .each do |target|
          nodes = variant_nodes(run_variants(target[:run]), target[:index])
          following = target[:blocks][target[:run].start]
          nodes.each do |node|
            following ? following.add_previous_sibling(node) : target[:parent].add_child(node)
          end
        end
      targets.each do |target|
        target[:blocks][target[:run].start...target[:run].finish].each(&:unlink)
      end

      unplaced.each_with_index do |item, offset|
        variant_nodes(source_variants(item), placed.size + offset).each do |node|
          document.add_child(node)
        end
      end

      document.to_html
    end

    def run_variants(run)
      { diff: diff_html(run), before: run.before.join, after: run.after.join }
    end

    def variant_nodes(variants, index)
      variants.flat_map do |variant, html|
        fragment = Nokogiri::HTML5.fragment(html)
        fragment.children.filter_map do |node|
          next if node.text? && node.text.blank?

          node = fragment.document.create_element("span", node.text) if node.text?
          node[ITEM_ATTRIBUTE] = index.to_s
          node[VARIANT_ATTRIBUTE] = variant.to_s
          node
        end
      end
    end

    def diff_html(run)
      before_tags, after_tags = [run.before, run.after].map { |blocks| tag_names(blocks) }
      # Mixing the tokens of, say, a paragraph and a table gives broken HTML.
      return whole_blocks_diff(run) if before_tags != after_tags && (before_tags | after_tags).many?

      diff = DiscourseDiff.new(run.before.join, run.after.join).inline_html
      container = Nokogiri::HTML5.fragment(diff).children.first
      merge_adjacent_marks(container)
      container.inner_html
    rescue ONPDiff::DiffLimitExceeded
      whole_blocks_diff(run)
    end

    # The diff marks every word on its own, in no fixed order. A replacement reads
    # best as one deletion followed by one insertion.
    def merge_adjacent_marks(container)
      container
        .css("ins, del")
        .each do |node|
          next if node.parent.nil?

          marks = [node]
          marks << marks.last.next_sibling while mark?(marks.last.next_sibling)
          deletion, insertion =
            %w[del ins].map do |name|
              first, *rest = marks.select { |mark| mark.name == name }
              rest.each { |mark| first.add_child(mark.unlink.children) }
              first
            end
          insertion.add_previous_sibling(deletion) if deletion && insertion
        end
    end

    def mark?(node)
      node&.element? && %w[ins del].include?(node.name) && node.attributes.empty?
    end

    def whole_blocks_diff(run)
      { "diff-del" => run.before, "diff-ins" => run.after }.flat_map do |css_class, blocks|
          blocks.map do |html|
            node = Nokogiri::HTML5.fragment(html).element_children.first
            node.add_class(css_class)
            node.to_html
          end
        end
        .join
    end

    def tag_names(blocks)
      blocks.map { |html| html[/\A<([a-z0-9]+)/i, 1] }
    end

    # Nothing marks where these belong in the post, so they end the document.
    def source_variants(item)
      change = item.changes.first
      return { diff: source_html("no_visible_change", change.diff_html) } if !too_complex?(item)

      variants = { diff: source_html("too_complex", change.diff_html) }
      if change.after_text.present?
        variants[:after] = source_html(
          "too_complex",
          "<pre>#{CGI.escapeHTML(change.after_text)}</pre>",
        )
      end
      variants
    end

    def source_html(reason, content)
      notice = I18n.t("discourse_suggested_edits.full_post.#{reason}")
      "<div class=\"suggested-edit-full-post__source\"><p>#{CGI.escapeHTML(notice)}</p>#{content}</div>"
    end

    def too_complex?(item)
      item.runs.nil?
    end

    def placed_details(item)
      before = item.runs.flat_map(&:before)
      after = item.runs.flat_map(&:after)
      details(item, before:, after:, excerpt: rendered_excerpt(after.presence || before))
    end

    def source_details(item)
      change = item.changes.first
      details(
        item,
        before: change.before_text,
        after: change.after_text,
        excerpt: truncate(change.after_text.presence || change.before_text),
      )
    end

    def details(item, before:, after:, excerpt:)
      kind =
        if before.present? == after.present?
          "changed"
        else
          after.present? ? "added" : "removed"
        end
      { change_ids: item.changes.map(&:id), kind:, excerpt: }
    end

    def rendered_excerpt(blocks)
      fragment = Nokogiri::HTML5.fragment(blocks.join(" "))
      truncate(fragment.text.presence || fragment.at_css("img[alt]").to_h["alt"])
    end

    def truncate(text)
      text.to_s.squish.truncate(EXCERPT_LENGTH, separator: " ", omission: "…")
    end
  end
end
