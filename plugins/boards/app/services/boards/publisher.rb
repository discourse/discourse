# frozen_string_literal: true

module Boards
  module Publisher
    CHANNEL_PREFIX = "/boards"
    AUDIENCE_PERMISSIONS = %w[view edit manage].freeze

    def self.after_commit(&block)
      DB.after_commit do
        block.call
      rescue StandardError => error
        Discourse.warn_exception(error, message: "Boards: failed to publish an update")
      end
    end
    private_class_method :after_commit

    def self.publish_board_updates_after_commit(board_ids)
      after_commit do
        audiences_for(Board.open.where(id: board_ids.to_a)).each do |board_id, audience|
          publish_to_audience!(
            board_id,
            { type: "board_updated", client_id: nil },
            audience[:group_ids],
            audience[:user_ids],
          )
        rescue StandardError => error
          Discourse.warn_exception(error, message: "Boards: failed to publish board #{board_id}")
        end
      end
    end

    def self.publish_placement_after_commit(
      board_id:,
      column_id:,
      card_id:,
      previous_column_id:,
      acting_user:
    )
      DB.after_commit do
        board = Board.open.find_by(id: board_id)
        card = board&.cards&.find_by(id: card_id, column_id:)
        next unless card

        payload = CardSerializer.new(card, root: false).as_json
        if previous_column_id.nil?
          publish_card_created!(board, payload, client_id: nil)
        elsif previous_column_id == column_id
          publish_card_updated!(board, payload, client_id: nil)
        else
          publish_card_moved!(board, payload, previous_column_id, acting_user:, client_id: nil)
        end
        if card.topic
          publish_topic_memberships_changed!(card.topic, client_id: nil, refresh_stream: true)
        end
      rescue StandardError => error
        Discourse.warn_exception(
          error,
          message: "Boards: failed to publish placement of card #{card_id}",
        )
      end
    end

    def self.publish_card_created!(board, card_payload, client_id:)
      publish_card_event!(board, "card_created", card_payload, client_id:)
    end

    def self.publish_card_updated!(board, card_payload, client_id:)
      publish_card_event!(board, "card_updated", card_payload, client_id:)
    end

    def self.publish_card_moved!(board, card_payload, old_column_id = nil, acting_user:, client_id:)
      after_commit do
        new_column_id = card_payload.with_indifferent_access[:column_id]
        if old_column_id && old_column_id.to_i != new_column_id.to_i
          committed_board = Board.open.find_by(id: board.id)
          next unless committed_board

          DiscourseEvent.trigger(
            :boards_card_moved,
            committed_board,
            card_payload.merge(old_column_id:),
            acting_user,
            continue_on_error: true,
          )
        end

        publish_card_event!(board, "card_moved", card_payload, client_id:)
      end
    end

    def self.publish_card_deleted!(board, card_id, topic:, client_id:)
      if topic
        publish_board_updated!(board, client_id:)
      else
        publish!(board, { type: "card_deleted", client_id: client_id, card_id: card_id })
      end
    end

    def self.publish_column_cleared!(board, column_id, client_id:)
      publish!(board, { type: "column_cleared", client_id: client_id, column_id: column_id })
    end

    def self.publish_board_updated!(board, client_id:)
      publish!(board, { type: "board_updated", client_id: client_id })
    end

    def self.publish_board_deleted_after_commit(board, client_id:)
      audience = audiences_for(Board.where(id: board.id))[board.id]
      return unless audience

      after_commit do
        publish_to_audience!(
          board.id,
          { type: "board_updated", client_id: },
          audience[:group_ids],
          audience[:user_ids],
        )
      end
    end

    def self.publish_columns_reordered!(board, column_order, client_id:)
      publish!(
        board,
        { type: "columns_reordered", client_id: client_id, column_order: column_order },
      )
    end

    def self.publish_board_archived!(board, client_id:)
      publish!(board, { type: "board_archived", client_id: client_id })
    end

    def self.publish_board_unarchived!(board, client_id:)
      publish!(board, { type: "board_unarchived", client_id: client_id })
    end

    def self.publish_topic_memberships_changed!(topic, client_id:, refresh_stream: false)
      data = { reload_topic: true, client_id: }
      data[:refresh_stream] = true if refresh_stream

      after_commit do
        committed_topic = Topic.find_by(id: topic.id)
        next unless committed_topic

        MessageBus.publish(
          "/topic/#{committed_topic.id}",
          data,
          committed_topic.secure_audience_publish_messages,
        )
      end
    end

    def self.publish_card_event!(board, type, card_payload, client_id:)
      if card_payload[:card_type] == "topic" || card_payload["card_type"] == "topic"
        publish_board_updated!(board, client_id:)
      else
        publish!(board, { type: type, client_id: client_id, card: card_payload })
      end
    end
    private_class_method :publish_card_event!

    def self.publish!(board, data)
      after_commit do
        boards = data[:type] == "board_archived" ? Board.all : Board.open
        audience = audiences_for(boards.where(id: board.id))[board.id]
        next unless audience

        publish_to_audience!(board.id, data, audience[:group_ids], audience[:user_ids])
      end
    end
    private_class_method :publish!

    def self.audiences_for(boards)
      Board.uncached { boards.acl_audiences_by_target_id(permissions: AUDIENCE_PERMISSIONS) }
    end
    private_class_method :audiences_for

    def self.publish_to_audience!(board_id, data, group_ids, user_ids)
      opts = {}
      # Anonymous viewers belong to no group, so a board readable by anonymous
      # users must broadcast to everyone rather than being group-restricted.
      if !group_ids.include?(Group::AUTO_GROUPS[:anonymous_users])
        opts[:group_ids] = group_ids if group_ids.present?
        opts[:user_ids] = user_ids if user_ids.present?
      end

      MessageBus.publish("#{CHANNEL_PREFIX}/#{board_id}", data, opts)
    end
    private_class_method :publish_to_audience!
  end
end
