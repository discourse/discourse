# frozen_string_literal: true

if defined?(DiscourseWorkflows)
  module DiscourseWorkflows
    module Nodes
      module MoveCardToColumn
        class V1 < DiscourseWorkflows::NodeType
          description(
            name: "action:move_card_to_column",
            version: "1.0",
            defaults: {
              icon: "arrow-right",
              color: "light-green",
            },
            group: "discourse_actions",
            available: -> { SiteSetting.boards_enabled },
            unavailable_reason_key: "discourse_workflows.node_unavailable.requires_boards",
            capabilities: {
              run_scope: "per_item",
            },
            output_contracts: [
              { schema: Boards::Workflows::Schema::MOVE_CARD_TO_COLUMN_OUTPUT_SCHEMA },
            ],
            properties: {
              board_id: {
                type: :integer,
                required: true,
                type_options: {
                  load_options_method: "boards",
                },
                ui: {
                  control: :combo_box,
                },
                control_options: {
                  filterable: true,
                  resets: ["column_id"],
                },
              },
              column_id: {
                type: :integer,
                required: true,
                type_options: {
                  load_options_method: "columns",
                  load_options_depends_on: ["board_id"],
                },
                display_options: {
                  show: {
                    board_id: [{ condition: { exists: true } }],
                  },
                },
                ui: {
                  control: :combo_box,
                },
                control_options: {
                  filterable: true,
                  load_selected_option: true,
                },
              },
              source_type: {
                type: :options,
                options: %w[card topic],
                no_data_expression: true,
              },
              card_id: {
                type: :integer,
                required: true,
                display_options: {
                  show: {
                    source_type: ["card", { condition: { exists: false } }],
                  },
                  hide: {
                    source_type: [{ condition: { exists: false } }],
                    card_id: [{ condition: { exists: false } }],
                  },
                },
              },
              topic_id: {
                type: :integer,
                required: true,
                display_options: {
                  show: {
                    source_type: ["topic", { condition: { exists: false } }],
                  },
                  hide: {
                    source_type: [{ condition: { exists: false } }],
                    card_id: [{ condition: { exists: true } }],
                    topic_id: [{ condition: { exists: false } }],
                  },
                },
              },
              constraint_fix: {
                type: :boolean,
                default: false,
                ui: {
                  expression: true,
                },
              },
              **actor_property(allow_anonymous: false),
            },
          )

          def self.load_options_context(context)
            guardian = context.guardian || context.user&.guardian
            return [] unless guardian&.authenticated? && !guardian.is_silenced?

            boards = Boards::Board.open.with_any_acl_permissions(guardian, %w[edit manage])
            case context.method_name
            when "boards"
              matching_options(boards.order(:name, :id).select(:id, :name), context, &:unicode_name)
            when "columns"
              board_id =
                Integer(context.get_current_node_parameter("board_id").to_s, 10, exception: false)
              return [] unless board_id&.positive?

              board = boards.find_by(id: board_id)
              return [] unless board

              matching_options(board.columns.select(:id, :title), context, &:unicode_title)
            end
          end

          def self.matching_options(records, context)
            records.filter_map do |record|
              name = yield record
              if context.filter == record.id.to_s || context.matches_filter?(name)
                { id: record.id, name: }
              end
            end
          end
          private_class_method :matching_options

          def execute(exec_ctx)
            items =
              exec_ctx.each_item do |_item, item_index|
                actor = exec_ctx.actor_from_parameter("actor_username", item_index)
                fields = %w[board_id column_id constraint_fix] + source_fields(exec_ctx, item_index)
                params = fields.index_with { |name| exec_ctx.get_node_parameter(name, item_index) }
                exec_ctx.ensure_no_expression_errors!
                wrap(move_card(actor, params, item_index))
              end
            [items]
          end

          private

          def source_fields(exec_ctx, item_index)
            case exec_ctx.get_node_parameter("source_type", item_index).presence
            when "card"
              ["card_id"]
            when "topic"
              ["topic_id"]
            when nil
              %w[card_id topic_id]
            else
              raise_node_error!(
                I18n.t("discourse_workflows.errors.move_card_to_column.invalid_source_type"),
                item_index:,
              )
            end
          end

          def move_card(actor, params, item_index)
            Boards::MoveCardToColumn.call(
              guardian: actor.guardian,
              params:,
              options: {
                skip_workflows: true,
              },
            ) do
              on_success do |card:, changed:, guardian:|
                {
                  "board_id" => card.board_id,
                  "column_id" => card.column_id,
                  "card_id" => card.id,
                  "topic_id" => card.topic_id,
                  "changed" => changed,
                  "topic" => card.topic && serialize_topic(card.topic, guardian:),
                }
              end
              on_failed_contract do |contract|
                raise_node_error!(contract.errors.full_messages.join(", "), item_index:)
              end
              on_failed_policy(:can_write_board) { raise_move_error!(:forbidden, item_index) }
              on_failed_policy(:can_discover_topic) { raise_move_error!(:not_found, item_index) }
              on_failed_policy(:can_fix_constraints) do
                raise_node_error!(
                  I18n.t("boards.errors.topic_does_not_match_constraints"),
                  item_index:,
                )
              end
              %i[board column requested_card topic].each do |model|
                on_model_not_found(model) { raise_move_error!(:not_found, item_index) }
              end
              on_model_not_found(:source_card) do |step|
                if step.exception.is_a?(Discourse::InvalidParameters)
                  raise_node_error!(step.exception.message, item_index:)
                end
                raise_move_error!(:not_found, item_index)
              end
              on_failed_step(:verify_column_visibility) do |step|
                raise_node_error!(step.error, item_index:)
              end
              on_exceptions(Discourse::InvalidParameters) do |error|
                raise_node_error!(error.message, item_index:)
              end
              on_exceptions(Discourse::InvalidAccess) { raise_move_error!(:forbidden, item_index) }
              on_exceptions(Discourse::NotFound, ActiveRecord::RecordNotFound) do
                raise_move_error!(:not_found, item_index)
              end
              on_failure do
                raise_node_error!(I18n.t("boards.errors.move_card_failed"), item_index:)
              end
            end
          end

          def raise_move_error!(reason, item_index)
            raise_node_error!(
              I18n.t("discourse_workflows.errors.move_card_to_column.#{reason}"),
              item_index:,
            )
          end
        end
      end
    end
  end
end
