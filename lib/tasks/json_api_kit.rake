# frozen_string_literal: true

namespace :json_api_kit do
  namespace :artifacts do
    desc "Generate committed JSON:API Kit artifacts"
    task generate: :environment do
      changes = JsonApiKit::Artifacts.generate

      if changes.empty?
        puts "JSON:API artifacts are already up to date"
      else
        changes.missing.each { puts "Created #{it}" }
        changes.outdated.each { puts "Updated #{it}" }
        changes.obsolete.each { puts "Removed #{it}" }
      end
    end

    desc "Fail if committed JSON:API Kit artifacts are out of date"
    task check: :environment do
      changes = JsonApiKit::Artifacts.check
      next puts "JSON:API artifacts are up to date" if changes.empty?

      changes.missing.each { puts "Missing: #{it}" }
      changes.outdated.each { puts "Out of date: #{it}" }
      changes.obsolete.each { puts "Obsolete: #{it}" }
      abort "JSON:API artifacts are out of date. Run `LOAD_PLUGINS=1 bin/rake json_api_kit:artifacts:generate`"
    end
  end
end
