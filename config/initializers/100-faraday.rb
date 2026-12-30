# frozen_string_literal: true

Rails.application.config.to_prepare { Faraday.default_adapter = FinalDestination::FaradayAdapter } # rubocop:disable Discourse/UseSafeHttpClient
