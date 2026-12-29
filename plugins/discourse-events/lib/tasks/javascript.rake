# frozen_string_literal: true

task "javascript:update_constants" => :environment do
  write_template(
    "../plugins/discourse-events/assets/javascripts/discourse/lib/constants.js",
    "update_constants",
    <<~JS,
    export const MAX_HOSTS = #{DiscourseEvents::Events::Event::MAX_HOSTS};
    export const MAX_REMINDERS = #{DiscourseEvents::Events::Event::MAX_REMINDERS};
  JS
  )

  timezone_definitions =
    "https://raw.githubusercontent.com/moment/moment-timezone/develop/data/meta/latest.json"

  unused_regions = %w[
    ecbtarget
    federalreserve
    federalreservebanks
    fedex
    nerc
    unitednations
    ups
    nyse
  ]

  holidays_country_overrides = { "gr" => "el" }

  require "holidays" if !defined?(Holidays)

  holiday_regions = Holidays.available_regions.map(&:to_s) - unused_regions

  time_zone_to_region = {}
  response = FinalDestination::HTTP.get_response(URI(timezone_definitions))
  unless response.code.to_i == 200
    raise FinalDestination::HTTPError.new("HTTP #{response.code}", status: response.code.to_i)
  end
  data = JSON.parse(response.body)
  data["zones"].sort.each do |timezone, timezone_data|
    country_code = timezone_data["countries"].first.downcase

    if holidays_country_overrides.include?(country_code)
      country_code = holidays_country_overrides[country_code]
    end

    next if !holiday_regions.include?(country_code)
    time_zone_to_region[timezone] = country_code
  end

  write_template(
    "../plugins/discourse-events/assets/javascripts/discourse/lib/regions.js",
    "update_constants",
    <<~JS,
    export const HOLIDAY_REGIONS = #{holiday_regions.to_json};

    export const TIME_ZONE_TO_REGION = #{time_zone_to_region.to_json};
  JS
  )
end
