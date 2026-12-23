# frozen_string_literal: true

module Boards
  class UpdateBoard
    include Service::Base
    include BoardWriteLock

    params do
      attribute :id, :integer
      attribute :client_id, :string

      validates :id, presence: true
    end

    model :board
    policy :can_manage

    transaction(requires_new: true) do
      step :lock_board
      policy :can_manage
      step :update_acl
      step :update_board
      step :remove_non_matching_cards
      step :create_histories
    end

    step :publish_update

    private

    def fetch_board(params:)
      Board.find_by(id: params.id)
    end

    def can_manage(guardian:, board:)
      guardian.can_manage_board?(board)
    end

    def update_acl(board:, guardian:)
      raw = context[:raw_board_params] || {}
      return if !raw.key?("acl") && !raw.key?("owner_user_ids")
      flattened_acl =
        raw["acl"] ||
          AccessControlList
            .where(target: board)
            .flattened_list
            .reject { |entry| entry[:permission] == Acl::Permissions::OWNER }

      AccessControlList::Apply.call(
        guardian:,
        params: {
          acl_target_type: board.class.name,
          acl_target_id: board.id,
          acl_entries: flattened_acl,
          source: Boards::PLUGIN_NAME,
          initial_owner_user_id: board.created_by_id,
          owner_user_ids: raw["owner_user_ids"],
        },
      ) do |result|
        on_success do |current_acl:, replacement:|
          context[:histories] ||= {}
          context[:histories][:permissions_changed] = {
            previous_permissions: current_acl.permission_lookup,
            new_permissions: replacement.permissions,
          }
        end

        on_failure do
          failed_steps =
            result.to_h.filter_map do |key, step|
              key if key.to_s.start_with?("result.") && step.failure?
            end
          Rails.logger.warn(
            "Failed to update ACL for board #{board.id} (#{flattened_acl.size} ACL entries): failed steps: #{failed_steps.join(", ")}",
          )
          fail!(I18n.t("boards.board.errors.acl_update_failed"))
        end
      end
    end

    def update_board(board:, guardian:)
      raw = context[:raw_board_params]&.dup || {}
      context[:histories] ||= {}
      if raw.key?("tag_names")
        raw["tag_ids"] = VisibleTagResolver.resolve_names!(raw.delete("tag_names"), guardian:)
      end
      raw["labels"] = LabelResolver.resolve!(raw["labels"], guardian:, board:) if raw.key?("labels")
      board.assign_attributes(raw.except("columns", "acl", "owner_user_ids"))
      board.updated_by_id = guardian.user.id

      if board.name_changed?
        context[:histories][:renamed] = { previous_value: board.name_was, new_value: board.name }
      end

      if board.category_ids_changed?
        context[:histories][:constraints_changed] ||= {}
        context[:histories][:constraints_changed].merge!(
          previous_category_ids: board.category_ids_was,
          new_category_ids: board.category_ids,
        )
      end

      if board.tag_ids_changed?
        context[:histories][:constraints_changed] ||= {}
        context[:histories][:constraints_changed].merge!(
          previous_tag_ids: board.tag_ids_was,
          new_tag_ids: board.tag_ids,
        )
      end

      if board.slug_changed?
        context[:histories][:slug_changed] = {
          previous_value: board.slug_was,
          new_value: board.slug,
        }
      end

      board.save!
    end

    def remove_non_matching_cards(board:, guardian:)
      context[:cards_removed_count] = board
        .cards
        .topic_visible_to(guardian)
        .outside_constraints(category_ids: board.category_ids, tag_ids: board.tag_ids)
        .delete_all
    end

    def create_histories(board:, guardian:, histories:)
      histories.each do |action, details|
        BoardHistory.create!(
          board:,
          acting_user: guardian.user,
          action: "board_#{action}",
          details:,
        )
      end
    end

    def publish_update(board:, params:)
      Publisher.publish_board_updated!(board, client_id: params.client_id)
    end
  end
end
