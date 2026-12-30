# frozen_string_literal: true

module Helpers
  def get_patreon_response(filename)
    File.read(Rails.root.join("plugins/discourse-patreon/spec/fixtures", filename))
  end
end

RSpec.configure { |config| config.include Helpers }
