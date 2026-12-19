# frozen_string_literal: true

module DiscourseEvents
  class RegistrationExportsController < BaseController
    requires_login
    skip_before_action :preload_json, :check_xhr

    def show
      export = Events::RegistrationExport.from_token(params.require(:token), current_user)
      no_store
      send_file_headers!(
        type: "application/zip",
        disposition: "attachment",
        filename: "event-registrations.zip",
      )
      Tempfile.create(anonymous: true, binmode: true) do |file|
        export.write_zip(file)
        response.headers["Content-Length"] = file.size.to_s
        reader = file.dup
        self.response_body = Rack::BodyProxy.new(reader.each(nil, 64.kilobytes)) { reader.close }
      end
    end
  end
end
