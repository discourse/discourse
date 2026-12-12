# frozen_string_literal: true

module JsonApiKit
  Endpoint = Data.define(:path, :http_method, :controller, :action_name, :operation)
end
