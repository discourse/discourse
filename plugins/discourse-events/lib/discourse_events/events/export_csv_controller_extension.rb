# frozen_string_literal: true

module DiscourseEvents
  module Events
    module ExportCsvControllerExtension
      def export_entity
        if post_event_export? &&
             guardian.can_export_entity?(params[:entity], nil, export_params[:args])
          if params[:entity] == "event_registrations"
            Jobs.enqueue(
              :prepare_event_registration_export,
              user_id: current_user.id,
              event_id: export_params.dig(:args, :id),
              include_email: current_user.admin?,
            )
          else
            Jobs.enqueue(
              :export_csv_file,
              entity: export_params[:entity],
              user_id: current_user.id,
              args: export_params[:args],
            )
          end
          StaffActionLogger.new(current_user).log_entity_export(export_params[:entity])
          render json: success_json
        else
          super
        end
      end

      private

      def export_params
        if post_event_export?
          @_export_params ||=
            begin
              params.require(:entity)
              params.permit(:entity, args: %i[id]).to_h
            end
        else
          super
        end
      end

      def post_event_export?
        %w[post_event event_registrations].include?(params[:entity])
      end
    end
  end
end
