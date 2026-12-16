# frozen_string_literal: true

module DiscourseAssign
  module AssignmentPermissions
    CATEGORY_ADDITIONAL_ASSIGN_ALLOWED_GROUPS = "additional_assign_allowed_on_groups"

    class << self
      # Without a target, these are the users the assigner may assign anywhere.
      def assignable_user_ids(target, assigner: nil)
        group_ids =
          if target
            global_group_ids | scoped_group_ids_for_category(category_id_for(target))
          elsif assigner&.guardian&.can_assign_globally?
            all_assign_allowed_group_ids
          else
            global_group_ids | scoped_group_ids_for_user(assigner)
          end

        admin_ids = User.human_users.admins.select(:id)
        member_ids = GroupUser.where(group_id: group_ids).select(:user_id)
        User.from("(#{admin_ids.to_sql} UNION #{member_ids.to_sql}) AS users").select(:id)
      end

      def assignment_audience(target, topic:)
        public_topic =
          topic.regular? && topic.visible? && !topic.shared_draft? && !topic.trashed? &&
            topic.category.present? && !topic.category.read_restricted?
        public_target =
          target.is_a?(Topic) ||
            (target.post_type == Post.types[:regular] && !target.hidden? && !target.trashed?)
        return assignable_user_ids(target).pluck(:id) if public_topic && public_target

        # Narrow the audience in SQL, then enforce discovery rules as well as visibility.
        assignable_users = assignable_user_ids(target)
        if !DiscourseAssign::Visibility.visible_to_all_users?(target)
          assignable_users =
            assignable_users.where(id: DiscourseAssign::Visibility.visible_users(target))
        end

        User
          .where(id: assignable_users)
          .find_each
          .filter_map do |user|
            guardian = user.guardian
            user.id if guardian.can_discover_topic?(topic) && guardian.can_see?(target)
          end
      end

      def assignable_groups(target, assigner:)
        groups = Group.assignable(assigner)
        return groups if !target

        groups.or(Group.where(id: scoped_group_ids_for_category(category_id_for(target))))
      end

      def all_assign_allowed_group_ids
        global_group_ids | all_scoped_group_ids
      end

      def category_id_for(target)
        case target
        when Topic
          target.category_id
        when Post
          target.topic&.category_id
        else
          nil
        end
      end

      def global_group_ids
        SiteSetting.assign_allowed_on_groups_map
      end

      def all_scoped_group_ids
        CategoryCustomField
          .where(name: CATEGORY_ADDITIONAL_ASSIGN_ALLOWED_GROUPS)
          .pluck(:value)
          .flat_map { |value| group_ids_from_value(value) }
          .uniq
      end

      def scoped_group_ids_for_user(user)
        return [] if user.blank?

        all_scoped_group_ids & user.group_ids
      end

      def scoped_group_ids_for_categories(category_ids)
        CategoryCustomField
          .where(category_id: category_ids, name: CATEGORY_ADDITIONAL_ASSIGN_ALLOWED_GROUPS)
          .pluck(:category_id, :value)
          .to_h
          .transform_values { |value| group_ids_from_value(value) }
      end

      def scoped_group_ids_for_category(category_id)
        return [] if category_id.blank?

        group_ids_from_value(
          CategoryCustomField.where(
            category_id:,
            name: CATEGORY_ADDITIONAL_ASSIGN_ALLOWED_GROUPS,
          ).pick(:value),
        )
      end

      private

      def group_ids_from_value(value)
        value.to_s.split("|").map(&:to_i).reject(&:zero?)
      end
    end
  end
end
