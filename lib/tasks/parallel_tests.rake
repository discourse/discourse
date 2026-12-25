# frozen_string_literal: true

if Rails.env.local?
  require "parallel_tests"
  require "parallel_tests/tasks"

  namespace :parallel do
    desc "Clone the test database for parallel test processes"
    task :clone, [:count] => :environment do |_, args|
      number_of_processes = ParallelTests.determine_number_of_processes(args[:count])
      database = ActiveRecord::Base.connection_db_config.database

      ActiveRecord::Base.remove_connection

      Parallel.each(1..number_of_processes, in_processes: 4) do |process_number|
        system(
          "createdb",
          "--maintenance-db=postgres",
          "--template=#{database}",
          "#{database}_#{process_number}",
          exception: true,
        )
      end
    end

    desc "Precompile LTR system test stylesheets into stylesheet_cache before cloning"
    task precompile_css: :environment do
      abort "parallel:precompile_css can only run in test environment" unless Rails.env.test?

      SiteSetting.refresh!
      had_force_hostname = SiteSetting.modified.key?(:force_hostname)
      previous_force_hostname = SiteSetting.force_hostname if had_force_hostname

      begin
        SiteSetting.force_hostname = ENV["CAPYBARA_SERVER_HOST"].presence || "localhost"

        targets =
          %i[common admin wizard] +
            Discourse.find_plugin_css_assets(
              include_disabled: true,
              mobile_view: true,
              desktop_view: true,
              include_admin: true,
            )

        targets.each do |target|
          builder = Stylesheet::Manager::Builder.new(target:, manager: nil)
          builder.compile unless builder.hydrate_from_cache!
        end

        Stylesheet::Manager.new(
          theme_id: SiteSetting.default_theme_id,
        ).color_scheme_stylesheet_details
      ensure
        if had_force_hostname
          SiteSetting.force_hostname = previous_force_hostname
        else
          SiteSetting.remove_override!(:force_hostname)
        end
      end
    end
  end
end
