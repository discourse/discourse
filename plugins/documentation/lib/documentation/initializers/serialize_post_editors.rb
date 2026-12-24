# frozen_string_literal: true

module ::Documentation
  module Initializers
    class SerializePostEditors < Initializer
      MAX_EDITORS = 25

      def apply
        plugin.add_to_serializer(
          :post,
          :doc_editors,
          include_condition: -> do
            object.post_number == 1 &&
              Documentation::Categories::Types::Documentation.simple_mode_enabled?(topic&.category)
          end,
        ) do
          if object.version <= 1 || !scope.can_view_edit_history?(object)
            users = object.user ? [object.user] : []
            total_count = users.length
          else
            revisions = PostRevision.where(post_id: object.id)
            revisions = revisions.where(hidden: false) unless scope.can_view_hidden_post_revisions?
            revision_user_ids =
              revisions.group(:user_id).order(Arel.sql("MAX(number) DESC")).pluck(:user_id)

            editor_ids = [*revision_user_ids, object.user_id].compact.uniq
            human_ids = editor_ids.reject { |id| id == Discourse::SYSTEM_USER_ID }
            editor_ids = human_ids if human_ids.present?

            if editor_ids == [object.user_id] && object.user
              users = [object.user]
              total_count = 1
            elsif editor_ids.length <= MAX_EDITORS
              users_by_id = User.where(id: editor_ids).index_by(&:id)
              users = editor_ids.filter_map { |id| users_by_id[id] }
              total_count = users.length
            else
              existing_ids = User.where(id: editor_ids).pluck(:id).to_set
              ordered_ids = editor_ids.select { |id| existing_ids.include?(id) }
              total_count = ordered_ids.length
              users_by_id = User.where(id: ordered_ids.first(MAX_EDITORS)).index_by(&:id)
              users = ordered_ids.first(MAX_EDITORS).filter_map { |id| users_by_id[id] }
            end
          end

          if users.present?
            {
              users:
                users.map do |user|
                  BasicUserSerializer.new(user, scope: scope, root: false).as_json
                end,
              total_count: total_count,
            }
          end
        end
      end
    end
  end
end
