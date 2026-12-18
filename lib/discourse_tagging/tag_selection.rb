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
      check_requirements: true,
      unlimited: false
    )
      @topic = topic
      @guardian = guardian
      @category = category
      @input = tags
      @append = append
      @moving = category&.id != topic.category_id
      @check_requirements = check_requirements
      @unlimited = unlimited
    end

    def submitted_tag_names
      resolved_submission[0]
    end

    def missing_parent_tags
      @missing_parent_tags ||=
        begin
          present_ids = existing_tags.map(&:id).to_set
          needed = []
          needed_ids = Set.new
          existing_tags.each do |tag|
            parents = resolve_required_parents_for(tag, present_ids:)
            next if parents.blank?

            parents.each do |parent|
              next if needed_ids.include?(parent.id)
              needed_ids << parent.id
              needed << parent
            end
          end
          needed
        end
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

    def resolved_submission
      @resolved_submission ||=
        begin
          names =
            DiscourseTagging.tags_for_saving(input_names, guardian, unlimited: @unlimited) || []
          DiscourseTagging.resolve_visible_synonyms(names, guardian)
        end
    end

    def inaccessible_synonym_names
      resolved_submission[1]
    end

    def input_names
      @input_names ||= DiscourseTagging.resolve_tag_input_names(@input, guardian)
    end

    def current_names
      @current_names ||= topic.persisted? ? topic.tags.pluck(:name) : topic.tags.map(&:name)
    end

    def invisible_current_names
      @invisible_current_names ||=
        if current_names.empty? || guardian.is_admin?
          []
        else
          current_names -
            DiscourseTagging.visible_tags(guardian).where(name: current_names).pluck(:name)
        end
    end

    def invisible_submitted_names
      return [] if submitted_tag_names.empty? || guardian.is_admin?

      existing = Tag.where_name(submitted_tag_names).pluck(:name)
      return [] if existing.empty?

      existing - DiscourseTagging.visible_tags(guardian).where(name: existing).pluck(:name)
    end

    def permitted?
      unless guardian.can_tag?(topic)
        topic.errors.add(:base, I18n.t("tags.user_not_permitted"))
        return false
      end

      readonly = DiscourseTagging.readonly_tag_names(guardian)
      readonly -= DiscourseTagging.permitted_tag_names(guardian) if readonly.present?
      disallowed =
        ((submitted_tag_names - current_names) & readonly) | invisible_submitted_names |
          inaccessible_synonym_names
      if disallowed.present?
        topic.errors.add(
          :base,
          DiscourseTagging.restricted_tag_disallowed_error(disallowed, guardian),
        )
        return false
      end

      removed = (current_names - selected_names) & readonly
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
      return true if submitted_tag_names.blank?

      # Implicit parents may be required even when the editor can't select them directly.
      DiscourseTagging.validate_category_restricted_tags(
        guardian,
        topic,
        category,
        submitted_tag_names,
      )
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

    def required_parents_map
      @required_parents_map ||=
        DiscourseTagging.transitive_required_tag_parents(existing_tags.map(&:id), category:)
    end

    def candidate_parents_by_id
      @candidate_parents_by_id ||=
        begin
          parent_ids = required_parents_map.values.flatten.uniq
          parent_ids.empty? ? {} : Tag.where(id: parent_ids).index_by(&:id)
        end
    end

    def category_allowed_parent_ids
      @category_allowed_parent_ids ||=
        begin
          parent_names = candidate_parents_by_id.values.map(&:name)
          return Set.new if parent_names.empty?

          allowed_ids =
            DiscourseTagging
              .filter_allowed_tags(nil, for_topic: true, category:, only_tag_names: parent_names)
              .map(&:id)
              .to_set

          if category.present? && !category.allow_global_tags && category.has_restricted_tags?
            allowed_ids |=
              DiscourseTagging.filter_allowed_tags(
                nil,
                for_topic: true,
                category: nil,
                only_tag_names: parent_names,
              ).map(&:id)
          end

          allowed_ids
        end
    end

    def allowed_parent_ids
      @allowed_parent_ids ||=
        begin
          return Set.new if candidate_parents_by_id.empty?

          current_ids =
            candidate_parents_by_id.values.filter_map do |tag|
              tag.id if current_names.include?(tag.name)
            end
          remaining_ids = (category_allowed_parent_ids - current_ids).to_a
          allowed = current_ids.to_set
          if remaining_ids.present?
            allowed |= DiscourseTagging.actor_allowed_parent_tag_ids(remaining_ids, guardian)
          end
          allowed
        end
    end

    def resolve_required_parents_for(tag, present_ids:)
      needed = []
      seen = present_ids.dup
      seen << tag.id
      queue = [tag.id]

      while (current_id = queue.shift)
        parent_ids = required_parents_map[current_id]
        next if parent_ids.blank? || parent_ids.any? { |id| seen.include?(id) }

        chosen =
          parent_ids.filter_map do |id|
            candidate_parents_by_id[id] if allowed_parent_ids.include?(id)
          end
        return nil if chosen.empty?

        chosen.each do |parent|
          next if seen.include?(parent.id)
          seen << parent.id
          needed << parent
          queue << parent.id
        end
      end

      needed
    end

    def valid_parent_tags?
      return true if required_parents_map.empty?

      existing_ids = existing_tags.map(&:id).to_set
      blocked =
        existing_tags.select do |tag|
          next false if !@moving && current_names.include?(tag.name)

          resolve_required_parents_for(tag, present_ids: existing_ids).nil?
        end
      return true if blocked.empty?

      topic.errors.add(
        :base,
        DiscourseTagging.restricted_tag_disallowed_error(blocked.map(&:name), guardian),
      )
      false
    end

    def valid_groups?
      unless DiscourseTagging.validate_one_tag_from_group_per_topic(
               nil,
               topic,
               category,
               existing_tags,
               viewer: guardian,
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
      existing_ids = existing_tags.map(&:id).to_set
      children = {}
      existing_tags.each do |child|
        parents = resolve_required_parents_for(child, present_ids: existing_ids)
        parents&.each { |parent| children[parent.id] = child.name }
      end
      conflicts.each_value do |tags|
        conflicting_names = tags.map { |tag| children.fetch(tag.id, tag.name) }.uniq
        topic.errors.add(
          :base,
          DiscourseTagging.limited_to_one_tag_from_group_error(conflicting_names, guardian),
        )
      end
      false
    end

    def meets_requirements?
      return true unless @check_requirements

      DiscourseTagging.validate_min_required_tags_for_category(
        guardian,
        topic,
        category,
        resolved_tags,
      ) &&
        DiscourseTagging.validate_required_tags_from_group(guardian, topic, category, resolved_tags)
    end

    def valid_selection?
      requested_resolved =
        submitted_tag_names.empty? || (resolved_tags.map(&:name) & submitted_tag_names).present? ||
          new_tags.present?

      if selected_names.empty? ||
           (requested_resolved && resolved_tags.present? && new_tags.all?(&:valid?))
        return true
      end

      added = submitted_tag_names - current_names
      visible_added = DiscourseTagging.filter_visible(Tag.where(name: added), guardian).pluck(:name)
      not_allowed = DiscourseTagging.tag_names_not_allowed_in_category(category, visible_added)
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
