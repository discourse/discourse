# frozen_string_literal: true

module Boards
  module Api
    class CardsController < ::Boards::BaseController
      before_action :ensure_logged_in, except: %i[show attachment]

      def show
        with_visible_card do |card|
          render json: {
                   card:
                     CardSerializer.new(
                       card,
                       root: false,
                       scope: guardian,
                       include_cooked_notes: true,
                       include_attachments: true,
                     ).as_json,
                 }
        end
      end

      def attachment
        if current_user.nil? && SiteSetting.prevent_anons_from_downloading_files
          raise Discourse::NotFound
        end

        with_visible_card do |card|
          upload = card.attachments.find_by(id: params[:upload_id])
          raise Discourse::NotFound if upload.blank?

          return redirect_to_attachment_preview(upload) if params[:preview] == "1"

          force_download = !FileHelper.is_inline_image?(upload.original_filename)
          expires_now

          if upload.secure? && SiteSetting.secure_uploads?
            redirect_to Discourse.store.url_for(upload, force_download:), allow_other_host: true
          else
            redirect_to force_download ? "#{upload.short_path}?dl=1" : upload.short_path
          end
        end
      end

      def create
        Boards::CreateCard.call(
          service_params.deep_merge(
            params: card_mutation_params.to_h.merge(board_id: params[:board_id]),
            options: {
              constraint_fix: constraint_fix_params,
            },
          ),
        ) do
          on_success do |card:, board:|
            payload = CardSerializer.new(card, root: false, scope: guardian).as_json
            publish_payload = CardSerializer.new(card, root: false).as_json
            Publisher.publish_card_created!(
              board,
              publish_payload,
              client_id: message_bus_client_id,
            )
            if card.topic.present?
              Publisher.publish_topic_memberships_changed!(
                card.topic,
                client_id: message_bus_client_id,
                # Constraint fixes may change the topic's category or tags, so the post
                # stream must be refreshed along with the topic metadata.
                refresh_stream: params[:constraint_fix].present?,
              )
            end
            Jobs.enqueue(Jobs::Boards::CardPostProcess, card_id: card.id, title: card.title)
            card.enqueue_notes_processing(current_user.id) if card.notes.present?
            render json: { card: payload }, status: :created
          end
          on_model_not_found(:board) { raise Discourse::NotFound }
          on_model_not_found(:column) do
            raise Discourse::NotFound.new(I18n.t("boards.errors.column_not_found"))
          end
          on_failed_policy(:can_write) { raise Discourse::InvalidAccess }
          on_failed_contract do |contract|
            render json: failed_json.merge(errors: contract.errors.full_messages),
                   status: :bad_request
          end
          on_failure { render json: failed_json, status: :unprocessable_entity }
        end
      end

      def update
        raw_params = card_mutation_params.to_h

        Boards::UpdateCard.call(
          service_params.deep_merge(
            params: raw_params.merge(board_id: params[:board_id], id: params[:id]),
            options: {
              raw_card_params: raw_params,
              constraint_fix: constraint_fix_params,
            },
          ),
        ) do
          on_success do |card:, board:, original_column_id:, adopted_floater_id:, notes_changed:|
            card.topic&.reload
            response = CardSerializer.new(card, root: false, scope: guardian).as_json
            publish_response = CardSerializer.new(card, root: false).as_json

            if adopted_floater_id
              Publisher.publish_card_deleted!(
                board,
                adopted_floater_id,
                topic: false,
                client_id: message_bus_client_id,
              )
              Publisher.publish_card_created!(
                board,
                publish_response,
                client_id: message_bus_client_id,
              )
            elsif card.column_id != original_column_id
              Publisher.publish_card_moved!(
                board,
                publish_response,
                original_column_id,
                acting_user: guardian.user,
                client_id: message_bus_client_id,
              )
            else
              Publisher.publish_card_updated!(
                board,
                publish_response,
                client_id: message_bus_client_id,
              )
            end

            if card.topic.present? && card.column_id != original_column_id
              Publisher.publish_topic_memberships_changed!(
                card.topic,
                client_id: message_bus_client_id,
                refresh_stream: params[:constraint_fix].present?,
              )
            end

            if raw_params.key?("title")
              Jobs.enqueue(Jobs::Boards::CardPostProcess, card_id: card.id, title: card.title)
            end

            card.enqueue_notes_processing(current_user.id) if notes_changed && card.notes.present?

            render json: { card: response, adopted_floater_id: adopted_floater_id }
          end
          on_model_not_found(:board) { raise Discourse::NotFound }
          on_model_not_found(:card) do
            raise Discourse::NotFound.new(I18n.t("boards.errors.card_not_found"))
          end
          on_model_not_found(:column) do
            raise Discourse::NotFound.new(I18n.t("boards.errors.column_not_found"))
          end
          on_failed_policy(:can_write) { raise Discourse::InvalidAccess }
          on_failed_policy(:can_see_card_topic) { raise Discourse::NotFound }
          on_failed_policy(:accepts_attachment_changes) do
            raise Discourse::InvalidParameters.new(
                    I18n.t("boards.errors.attachments_require_floater"),
                  )
          end
          on_failed_policy(:notes_within_length_limit) do
            raise Discourse::InvalidParameters.new(
                    I18n.t("boards.errors.notes_too_long", count: Card::MAX_NOTES_LENGTH),
                  )
          end
          on_failed_contract do |contract|
            render json: failed_json.merge(errors: contract.errors.full_messages),
                   status: :bad_request
          end
          on_failure { render json: failed_json, status: :unprocessable_entity }
        end
      end

      def clear
        Boards::ClearColumn.call(
          service_params.deep_merge(
            params: {
              board_id: params[:board_id],
              column_id: params[:column_id],
            },
          ),
        ) do
          on_success do |board:, column:|
            Publisher.publish_column_cleared!(board, column.id, client_id: message_bus_client_id)
            head :no_content
          end
          on_model_not_found(:board) { raise Discourse::NotFound }
          on_model_not_found(:column) do
            raise Discourse::NotFound.new(I18n.t("boards.errors.column_not_found"))
          end
          on_failed_policy(:can_write) { raise Discourse::InvalidAccess }
          on_failed_contract do |contract|
            render json: failed_json.merge(errors: contract.errors.full_messages),
                   status: :bad_request
          end
          on_failure { render json: failed_json, status: :unprocessable_entity }
        end
      end

      def destroy
        Boards::DestroyCard.call(
          service_params.deep_merge(params: { board_id: params[:board_id], id: params[:id] }),
        ) do
          on_success do |card:, board:|
            Publisher.publish_card_deleted!(
              board,
              card.id,
              topic: card.topic?,
              client_id: message_bus_client_id,
            )

            if card.topic.present?
              Publisher.publish_topic_memberships_changed!(
                card.topic,
                client_id: message_bus_client_id,
              )
            end

            head :no_content
          end
          on_model_not_found(:board) { raise Discourse::NotFound }
          on_model_not_found(:card) do
            raise Discourse::NotFound.new(I18n.t("boards.errors.card_not_found"))
          end
          on_failed_policy(:can_write) { raise Discourse::InvalidAccess }
          on_failed_policy(:can_see_card_topic) { raise Discourse::NotFound }
          on_failed_policy(:card_is_deletable) do
            render json: {
                     errors: [I18n.t("boards.errors.topic_covered_by_filter")],
                   },
                   status: :unprocessable_entity
          end
          on_failed_contract do |contract|
            render json: failed_json.merge(errors: contract.errors.full_messages),
                   status: :bad_request
          end
          on_failure { render json: failed_json, status: :unprocessable_entity }
        end
      end

      def view
        Boards::ViewCard.call(service_params) do
          on_success { head :no_content }
          on_model_not_found(:card) { raise Discourse::NotFound }
          on_failed_policy(:is_logged_in) { raise Discourse::InvalidAccess }
          on_failed_policy(:can_view_card) { raise Discourse::InvalidAccess }
        end
      end

      private

      def redirect_to_attachment_preview(upload)
        raise Discourse::NotFound unless FileHelper.heif_extension?(upload.extension)

        expires_now
        hijack do
          thumbnail = OptimizedImage.create_for(upload, 120, 120, format: "jpg")
          if thumbnail&.url.blank?
            head :not_found
          else
            url =
              if upload.secure?
                Discourse.store.signed_url_for_path(
                  thumbnail.url,
                  include_content_disposition: false,
                )
              else
                Discourse.store.cdn_url(thumbnail.url)
              end
            redirect_to url, allow_other_host: true
          end
        end
      end

      def with_visible_card
        Boards::FetchCard.call(service_params.deep_merge(params: { card_id: params[:id] })) do
          on_success { |card:| yield card }
          on_failed_contract do |contract|
            render json: failed_json.merge(errors: contract.errors.full_messages),
                   status: :bad_request
          end
          on_model_not_found(:card) { raise Discourse::NotFound }
          on_failed_policy(:can_view_card) { raise Discourse::InvalidAccess }
        end
      end
    end
  end
end
