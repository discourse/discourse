# frozen_string_literal: true

require "csv"
require "zip"

module DiscourseEvents
  module Events
    class RegistrationExport
      METADATA_COLUMNS = %w[submitted_at occurrence_starts_at recurring withdrawn_at].freeze

      def self.download_url(event, user, include_email:)
        token =
          verifier.generate(
            {
              "event_id" => event.id,
              "user_id" => user.id,
              "include_email" => include_email,
              "last_id" => event.registrations.maximum(:id) || 0,
            },
            expires_in: UserExport::DESTROY_CREATED_BEFORE,
          )
        path =
          DiscourseEvents::Engine.routes.url_helpers.registration_export_path(
            token:,
            script_name: Discourse.base_path,
          )
        "#{Discourse.base_url_no_prefix}#{path}"
      end

      def self.from_token(token, user)
        data = verifier.verified(token)
        raise Discourse::NotFound unless data && data.fetch("user_id") == user.id
        new(
          Event.visible.find(data.fetch("event_id")),
          user,
          include_email: data.fetch("include_email"),
          last_id: data.fetch("last_id"),
        )
      end

      def self.verifier
        Rails.application.message_verifier(
          "event-registration-export-#{RailsMultisite::ConnectionManagement.current_db}",
        )
      end
      private_class_method :verifier

      def initialize(event, user, include_email: user.admin?, last_id: nil)
        user.guardian.ensure_can_export_event_registrations!(event)
        raise Discourse::InvalidAccess if include_email && !user.admin?
        @identity_columns = include_email ? %w[username email] : %w[username]
        @rows = event.registrations.where(id: ..(last_id || event.registrations.maximum(:id) || 0))
      end

      def header
        @identity_columns + METADATA_COLUMNS + columns.values.map { |label| safe_cell(label) }
      end

      def write_zip(file)
        Zip::OutputStream
          .write_buffer(file) do |zip|
            zip.put_next_entry("event-registrations.csv")
            zip << Encodings::BOM
            csv = CSV.new(zip)
            csv << header
            each_row { |row| csv << row }
          end
          .close
        file.rewind
      end

      def each_row
        return enum_for(__method__) unless block_given?
        rows =
          @rows.select(
            :id,
            :definition,
            :answers,
            :created_at,
            :occurrence_starts_at,
            :recurring,
            :withdrawn_at,
            *@identity_columns,
          )
        rows.find_each do |row|
          fields = row.answer_fields.index_by { |field| field["id"] }
          values = columns.keys.map { |id| row.display_answer(fields[id]) if fields[id] }
          yield(
            [
              *row.slice(*@identity_columns).values,
              row.created_at.utc.iso8601,
              row.occurrence_starts_at.utc.iso8601,
              row.recurring,
              row.withdrawn_at&.utc&.iso8601,
              *values,
            ].map { |value| safe_cell(value) }
          )
        end
      end

      private

      def columns
        @columns ||=
          begin
            columns = {}
            @rows
              .select(:id, :definition)
              .find_each do |row|
                row.answer_fields.each { |field| columns[field["id"]] = field["label"] }
              end
            seen = Set.new(%w[username email] + METADATA_COLUMNS)
            columns.transform_values! do |label|
              candidate = label
              suffix = 1
              while !seen.add?(candidate)
                suffix += 1
                candidate = "#{label} (#{suffix})"
              end
              candidate
            end
            columns
          end
      end

      def safe_cell(value)
        return value unless value.is_a?(String) && value.match?(/\A(?:\s*[=+@-]|[\t\r\n])/)
        "'#{value}"
      end
    end
  end
end
