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

    desc "Clone the multisite test database from the primary test database"
    task clone_multisite: :environment do
      abort "parallel:clone_multisite can only run in test environment" unless Rails.env.test?

      database =
        ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: "primary").database
      site = MultisiteTestHelpers::MULTISITE_TEST_SITE
      multisite_database =
        YAML.load_file(MultisiteTestHelpers::MULTISITE_CONFIG_PATH).dig(site, "database")

      ActiveRecord::Base.remove_connection

      system(
        "createdb",
        "--maintenance-db=postgres",
        "--template=#{database}",
        multisite_database,
        exception: true,
      )

      ActiveRecord::Base.establish_connection

      MultisiteTestHelpers.with_multisite_test_connection do
        SiteSetting.where(
          name: %w[
            global_notice
            has_login_hint
            notification_email
            vapid_base_url
            vapid_public_key
            vapid_private_key
            vapid_public_key_bytes
            push_api_secret_key
          ],
        ).delete_all

        DB.exec(<<~SQL, prefix: "/uploads/#{site}/")
          UPDATE uploads
          SET url = regexp_replace(url, '^/uploads/default/', :prefix)
          WHERE url LIKE '/uploads/default/%';

          UPDATE optimized_images
          SET url = regexp_replace(url, '^/uploads/default/', :prefix)
          WHERE url LIKE '/uploads/default/%';
        SQL

        source_uploads_dir = Rails.public_path.join("uploads/default")
        if source_uploads_dir.exist?
          target_uploads_dir = Rails.public_path.join("uploads", site)
          FileUtils.mkdir_p(target_uploads_dir)
          FileUtils.cp_r("#{source_uploads_dir}/.", target_uploads_dir)
        end

        SiteSetting.refresh!
        SeedFu.quiet = true
        SeedFu.seed(
          Rails.root.join("db/fixtures"),
          %r{/99(?:0_settings|1_vapid_keys|2_push_api_secret_key)\.rb\z},
        )
      end
    end
  end
end
