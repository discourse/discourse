# frozen_string_literal: true

module DiscourseTagging
  # The tags we end up with on a topic can be a bit different to the ones the
  # user selected. We might need to resolve a synonym, keep a tag the user
  # can't see or add a mandatory parent tag.
  #
  # If we're just setting or appending tags we can call `apply` straight away.
  #
  #   DiscourseTagging::TagSelection.new(topic:, guardian:, tags: ["corolla"]).apply
  #   DiscourseTagging::TagSelection.new(topic:, guardian:, tags: ["hybrid"], append: true).apply
  #
  # Say the topic is already tagged `corolla` and we're moving it to a category
  # where `corolla` requires the parent tag `toyota`. We can see what we'd end
  # up with without creating any tags or moving the topic.
  #
  #   selection = DiscourseTagging::TagSelection.new(
  #     topic:, guardian:, category:, tags: ["corolla"]
  #   )
  #   selection.changed?                       # => true
  #   selection.resolved_tags.map(&:name).sort # => ["corolla", "toyota"]
  #
  # This is handy in `PostRevisor` since the new category might require two
  # tags. We can check `selection.valid?` before moving the topic, then call
  # `selection.apply` on the same selection afterwards.
  class TagSelection
    def initialize(
      topic:,
      guardian:,
      tags:,
      category: topic.category,
      append: false,
      current_tag_names: nil
    )
      @topic = topic
      @guardian = guardian
      @category = category
      @input = tags
      @append = append
      @moving = category&.id != topic.category_id
      @current_names = current_tag_names
    end

    def submitted_tag_names
      @submitted_tag_names ||=
        begin
          names = DiscourseTagging.tags_for_saving(input_names, guardian) || []
          kept_proposed = input_names.select { |name| current_names.include?(name) } - names
          names += kept_proposed if kept_proposed.present?
          synonyms =
            DiscourseTagging
              .filter_visible(Tag.where_name(names), guardian)
              .where.not(target_tag_id: nil)
              .includes(:target_tag)
              .index_by(&:name)
          names.map { |name| synonyms[name]&.target_tag&.name || name }.uniq
        end
    end

    def missing_parent_tags
      @missing_parent_tags ||=
        Tag.where(id: parents_by_child.values.flatten.uniq & allowed_parent_ids.to_a).to_a
    end

    def resolved_tags
      @resolved_tags ||= existing_tags + new_tags + missing_parent_tags
    end

    def changed?
      resolved_tags.map(&:name).sort != current_names.sort
    end

    def valid?
      return @valid if defined?(@valid)

      @valid =
        permitted? && allowed_in_category? && valid_parent_tags? && valid_groups? &&
          meets_requirements? && valid_selection?
    end

    def apply
      return false unless valid?
      return true if @moving && !changed?

      new_tags.each(&:save!)
      yield(resolved_tags) if block_given?

      topic.tags = resolved_tags
      topic.tags_changed = true
      DiscourseEvent.trigger(
        :topic_tags_changed,
        topic,
        old_tag_names: current_names,
        new_tag_names: topic.tags.map(&:name),
        user: guardian.user,
      )
      true
    end

    private

    attr_reader :topic, :guardian, :category

    def input_names
      return [] if @input.blank?
      items = Array(@input)
      return items if items.all?(String)

      ids = []
      names = []
      items.each do |tag|
        if tag.is_a?(String)
          names << tag if tag.present?
        elsif tag.is_a?(Hash) || tag.is_a?(ActionController::Parameters)
          id = tag[:id].presence || tag["id"].presence
          if id.is_a?(Integer) || (id.is_a?(String) && id.match?(/\A\d+\z/))
            ids << id.to_i
          elsif id.nil? && (name = tag[:name].presence || tag["name"].presence).is_a?(String)
            names << name
          end
        end
      end
      scope = @moving ? Tag.visible(guardian) : Tag
      names + (ids.present? ? scope.where(id: ids).pluck(:name) : [])
    end

    def current_names
      @current_names ||= topic.tags.pluck(:name)
    end

    def hidden_names
      @hidden_names ||= DiscourseTagging.hidden_tag_names(guardian)
    end

    def permitted?
      unless guardian.can_tag?(topic)
        topic.errors.add(:base, I18n.t("tags.user_not_permitted"))
        return false
      end

      readonly = DiscourseTagging.readonly_tag_names(guardian)
      readonly -= DiscourseTagging.permitted_tag_names(guardian) if readonly.present?
      disallowed = (submitted_tag_names - current_names) & (readonly | hidden_names)
      if disallowed.present?
        visible_disallowed = disallowed - hidden_names
        msg =
          if visible_disallowed.size == disallowed.size
            I18n.t("tags.restricted_tag_disallowed", tag: disallowed.join(" "))
          else
            I18n.t("tags.forbidden.invalid", count: disallowed.size)
          end
        topic.errors.add(:base, msg)
        return false
      end

      removed = (current_names - submitted_tag_names) & readonly
      if removed.present?
        topic.errors.add(
          :base,
          I18n.t("tags.restricted_tag_remove_disallowed", tag: removed.join(" ")),
        )
        return false
      end

      true
    end

    def allowed_in_category?
      return true unless @moving

      # Implicit parents may be required even when the editor can't select them directly.
      DiscourseTagging.validate_category_restricted_tags(
        guardian,
        topic,
        category,
        submitted_tag_names,
      )
    end

    def invisible_current_names
      return [] if current_names.empty? || guardian.is_admin?

      @invisible_current_names ||=
        Tag
          .where(name: current_names)
          .where.not(id: DiscourseTagging.visible_tags(guardian).select(:id))
          .pluck(:name)
    end

    def selected_names
      @selected_names ||= submitted_tag_names | (@append ? current_names : invisible_current_names)
    end

    def existing_tags
      return [] if selected_names.empty?

      @existing_tags ||=
        begin
          # The editor's permissions are checked separately so we can retain hidden tags.
          allowed =
            DiscourseTagging.filter_allowed_tags(
              nil,
              for_topic: true,
              category:,
              selected_tags: selected_names,
              only_tag_names: selected_names,
            )
          Tag.where(id: allowed.map(&:id)).or(Tag.where(name: current_names & selected_names)).to_a
        end
    end

    def new_tags
      @new_tags ||= build_new_tags
    end

    def build_new_tags
      return [] if existing_tags.size == selected_names.size
      return [] if category && !category.allow_global_tags && category.has_restricted_tags?

      new_names = selected_names - Tag.where_name(selected_names).pluck(:name)
      new_names.map { |name| Tag.new(name:) }
    end

    def parents_by_child
      @parents_by_child ||=
        begin
          tag_ids = existing_tags.map(&:id)
          if tag_ids.empty?
            {}
          else
            groups =
              TagGroup
                .joins(:tag_group_memberships)
                .where(tag_group_memberships: { tag_id: tag_ids })
                .where.not(parent_tag_id: nil)

            if category
              global_groups = groups.where.not(id: CategoryTagGroup.select(:tag_group_id))
              groups =
                if category.has_restricted_tags?
                  category_groups =
                    groups.where(id: category.category_tag_groups.select(:tag_group_id))
                  category.allow_global_tags ? global_groups.or(category_groups) : category_groups
                else
                  global_groups
                end
            end

            groups
              .pluck("tag_group_memberships.tag_id", :parent_tag_id)
              .group_by(&:first)
              .transform_values { |memberships| memberships.map(&:last) }
              .reject { |_, parent_ids| tag_ids.intersect?(parent_ids) }
          end
        end
    end

    def allowed_parent_ids
      @allowed_parent_ids ||=
        begin
          parent_ids = parents_by_child.values.flatten.uniq
          if parent_ids.empty?
            Set.new
          elsif guardian.is_admin?
            Tag.where(id: parent_ids).pluck(:id).to_set
          else
            candidate_tags = Tag.where(id: parent_ids).to_a
            existing_on_topic_ids =
              candidate_tags.filter_map { |t| t.id if current_names.include?(t.name) }.to_set
            visible_ids =
              DiscourseTagging.visible_tags(guardian).where(id: parent_ids).pluck(:id).to_set
            readonly = DiscourseTagging.readonly_tag_names(guardian)
            readonly -= DiscourseTagging.permitted_tag_names(guardian) if readonly.present?
            restricted_to =
              DiscourseTagging.restricted_category_ids_by_tag_name(candidate_tags.map(&:name))

            candidate_tags.each_with_object(existing_on_topic_ids.dup) do |tag, allowed|
              next if visible_ids.exclude?(tag.id)
              next if readonly.include?(tag.name)
              if restricted_to.key?(tag.name) &&
                   (category.blank? || !restricted_to[tag.name].include?(category.id))
                next
              end
              allowed << tag.id
            end
          end
        end
    end

    def valid_parent_tags?
      return true if parents_by_child.empty?

      tags_by_id = existing_tags.index_by(&:id)
      blocked =
        parents_by_child.filter_map do |child_id, parent_ids|
          tag = tags_by_id[child_id]
          next if tag.nil? || (!@moving && current_names.include?(tag.name))
          tag.name if (parent_ids & allowed_parent_ids.to_a).empty?
        end
      return true if blocked.empty?

      visible_blocked =
        DiscourseTagging.filter_visible(Tag.where(name: blocked), guardian).pluck(:name)
      msg =
        if visible_blocked.size == blocked.size
          I18n.t("tags.restricted_tag_disallowed", tag: blocked.join(" "))
        else
          I18n.t("tags.forbidden.invalid", count: blocked.size)
        end
      topic.errors.add(:base, msg)
      false
    end

    def valid_groups?
      unless DiscourseTagging.validate_one_tag_from_group_per_topic(
               nil,
               topic,
               category,
               existing_tags,
             )
        return false
      end
      return true if missing_parent_tags.empty?

      conflicts =
        DiscourseTagging.filter_tags_violating_one_tag_from_group_per_topic(
          nil,
          category,
          resolved_tags,
        )
      return true if conflicts.empty?

      # Report the child the editor can remove when an implicit parent caused the conflict.
      tags_by_id = existing_tags.index_by(&:id)
      children = {}
      parents_by_child.each do |child_id, parent_ids|
        parent_ids.each { |parent_id| children[parent_id] = tags_by_id.fetch(child_id).name }
      end
      conflicts.each_value do |tags|
        conflicting_names = tags.map { |tag| children.fetch(tag.id, tag.name) }.uniq.sort
        topic.errors.add(
          :base,
          I18n.t("tags.limited_to_one_tag_from_group", tags: conflicting_names.join(", ")),
        )
      end
      false
    end

    def meets_requirements?
      DiscourseTagging.validate_min_required_tags_for_category(
        guardian,
        topic,
        category,
        resolved_tags,
      ) &&
        DiscourseTagging.validate_required_tags_from_group(guardian, topic, category, resolved_tags)
    end

    def valid_selection?
      return true if selected_names.empty? || (resolved_tags.present? && new_tags.all?(&:valid?))

      added = submitted_tag_names - current_names
      not_allowed = DiscourseTagging.tag_names_not_allowed_in_category(category, added)
      if not_allowed.present?
        topic.errors.add(
          :base,
          I18n.t(
            "tags.forbidden.tag_not_allowed_in_category",
            count: not_allowed.size,
            tags: not_allowed.sort.join(", "),
            category: category.name,
          ),
        )
      else
        topic.errors.add(:base, I18n.t("tags.forbidden.invalid", count: added.size))
      end
      false
    end
  end
end
