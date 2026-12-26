# frozen_string_literal: true

RSpec.describe Admin::ThemesController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  let(:repo) { setup_git_repo("about.json" => { name: "discourse-branch-header" }.to_json) }

  let(:repo_url) do
    MockGitImporter.register("https://github.com/discourse/discourse-brand-header.git", repo)
  end

  around(:each) { |group| MockGitImporter.with_mock { group.run } }

  describe "#update_source" do
    fab!(:theme)

    let(:other_repo) { setup_git_repo("about.json" => { name: "other-theme" }.to_json) }

    let(:other_repo_url) do
      MockGitImporter.register("https://github.com/discourse/other-theme.git", other_repo)
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "updates the remote theme source" do
        theme.remote_theme =
          RemoteTheme.create!(remote_url: repo_url, branch: "main", local_version: "abc")
        theme.save!

        put "/admin/themes/#{theme.id}/source.json",
            params: {
              remote_url: other_repo_url,
              branch: "develop",
            }

        expect(response.status).to eq(200)
        theme.reload
        expect(theme.remote_theme.remote_url).to eq(other_repo_url)
        expect(theme.remote_theme.branch).to eq("develop")
      end

      it "adopts the name and type of the new source without installing its components" do
        add_to_git_repo(
          other_repo,
          "about.json" => {
            name: "comp",
            component: true,
            components: ["https://github.com/discourse/missing.git"],
          }.to_json,
        )
        theme.update!(remote_theme: RemoteTheme.create!(remote_url: repo_url, local_version: "abc"))

        put "/admin/themes/#{theme.id}/source.json", params: { remote_url: other_repo_url }

        expect(response.status).to eq(200)
        expect(theme.reload).to have_attributes(name: "comp", component: true)
        expect(theme.remote_theme.local_version).to be_present
      end

      it "returns the components it couldn't install when finishing a placeholder" do
        missing_url = "https://github.com/discourse/missing.git"
        add_to_git_repo(
          other_repo,
          "about.json" => { name: "other-theme", components: [missing_url] }.to_json,
        )
        theme.update!(remote_theme: RemoteTheme.create!(remote_url: repo_url))

        put "/admin/themes/#{theme.id}/source.json", params: { remote_url: other_repo_url }

        expect(response.status).to eq(200)
        expect(response.parsed_body["skipped_components"]).to contain_exactly(
          "url" => missing_url,
          "error" => I18n.t("themes.import_error.git"),
        )
      end

      it "refuses to turn the default theme into a component" do
        add_to_git_repo(other_repo, "about.json" => { name: "comp", component: true }.to_json)
        theme.update!(remote_theme: RemoteTheme.create!(remote_url: repo_url, local_version: "abc"))
        theme.set_default!

        put "/admin/themes/#{theme.id}/source.json", params: { remote_url: other_repo_url }

        expect(response.status).to eq(422)
        expect(theme.reload.component).to eq(false)
      end

      it "returns error for non-git theme" do
        put "/admin/themes/#{theme.id}/source.json", params: { remote_url: other_repo_url }

        expect(response.status).to eq(400)
      end

      it "returns error for zip-imported theme" do
        theme.remote_theme = RemoteTheme.create!(remote_url: "")
        theme.save!

        put "/admin/themes/#{theme.id}/source.json", params: { remote_url: other_repo_url }

        expect(response.status).to eq(400)
      end

      it "returns error for missing remote_url" do
        theme.remote_theme = RemoteTheme.create!(remote_url: repo_url)
        theme.save!

        put "/admin/themes/#{theme.id}/source.json", params: { remote_url: "" }

        expect(response.status).to eq(400)
      end

      it "returns error for disallowed repo when allowlist is configured" do
        global_setting :allowed_theme_repos, repo_url
        theme.remote_theme = RemoteTheme.create!(remote_url: repo_url)
        theme.save!

        put "/admin/themes/#{theme.id}/source.json",
            params: {
              remote_url: "https://github.com/not-allowed/theme.git",
            }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to include(
          I18n.t(
            "themes.import_error.not_allowed_theme",
            { repo: "https://github.com/not-allowed/theme.git" },
          ),
        )
      end

      it "can use SSH key from Redis" do
        theme.remote_theme = RemoteTheme.create!(remote_url: repo_url, local_version: "abc")
        theme.save!
        Discourse.redis.setex("ssh_key_test_public_key", 1.hour, "test_private_key")

        put "/admin/themes/#{theme.id}/source.json",
            params: {
              remote_url: other_repo_url,
              public_key: "test_public_key",
            }

        expect(response.status).to eq(200)
        expect(theme.reload.remote_theme.private_key).to eq("test_private_key")
      end

      it "returns error when SSH key has expired" do
        theme.remote_theme = RemoteTheme.create!(remote_url: repo_url)
        theme.save!

        put "/admin/themes/#{theme.id}/source.json",
            params: {
              remote_url: other_repo_url,
              public_key: "expired_key",
            }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("themes.import_error.ssh_key_gone"),
        )
      end

      it "reverts changes when the new source cannot be fetched" do
        theme.remote_theme =
          RemoteTheme.create!(
            remote_url: repo_url,
            branch: "main",
            private_key: "old_key",
            local_version: "abc",
            remote_version: "def",
            commits_behind: 2,
          )
        theme.save!
        Discourse.redis.setex("ssh_key_new_public_key", 1.hour, "new_key")
        RemoteTheme.any_instance.expects(:reload).once

        put "/admin/themes/#{theme.id}/source.json",
            params: {
              remote_url: "https://github.com/discourse/missing-theme.git",
              branch: "develop",
              public_key: "new_public_key",
            }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t("themes.import_error.git"))

        theme.reload
        expect(theme.remote_theme.remote_url).to eq(repo_url)
        expect(theme.remote_theme.branch).to eq("main")
        expect(theme.remote_theme.private_key).to eq("old_key")
        expect(theme.remote_theme.local_version).to eq("abc")
        expect(theme.remote_theme.remote_version).to eq("def")
        expect(theme.remote_theme.commits_behind).to eq(2)
        expect(theme.remote_theme.last_error_text).to eq(nil)
      end

      it "reverts changes when a settings migration fails" do
        initial_repo =
          setup_git_repo(
            "about.json" => {
              name: "migration-theme",
              about_url: "https://original.example.com/about",
            }.to_json,
            "settings.yml" => <<~YAML,
              some_setting:
                type: string
                default: default value
            YAML
          )
        initial_repo_url =
          MockGitImporter.register("https://example.com/migration-source-theme.git", initial_repo)
        migration_theme = RemoteTheme.import_theme(initial_repo_url)
        migration_theme.remote_theme.update!(branch: "main", private_key: "old_key")

        original_remote_version = migration_theme.remote_theme.remote_version
        original_local_version = migration_theme.remote_theme.local_version

        replacement_repo =
          setup_git_repo(
            "about.json" => {
              name: "migration-theme",
              about_url: "https://updated.example.com/about",
            }.to_json,
            "settings.yml" => <<~YAML,
              some_setting:
                type: string
                default: default value
            YAML
            "migrations/settings/0001-bad-migration.js" => <<~JS,
              export default function migrate(settings) {
                return null;
              }
            JS
          )
        replacement_repo_url =
          MockGitImporter.register(
            "https://example.com/migration-replacement-theme.git",
            replacement_repo,
          )
        Discourse.redis.setex("ssh_key_migration_public_key", 1.hour, "new_key")

        put "/admin/themes/#{migration_theme.id}/source.json",
            params: {
              remote_url: replacement_repo_url,
              branch: "develop",
              public_key: "migration_public_key",
            }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("themes.import_error.migrations.no_returned_value", name: "0001-bad-migration"),
        )

        migration_theme.reload
        expect(migration_theme.remote_theme.remote_url).to eq(initial_repo_url)
        expect(migration_theme.remote_theme.branch).to eq("main")
        expect(migration_theme.remote_theme.private_key).to eq("old_key")
        expect(migration_theme.remote_theme.about_url).to eq("https://original.example.com/about")
        expect(migration_theme.remote_theme.remote_version).to eq(original_remote_version)
        expect(migration_theme.remote_theme.local_version).to eq(original_local_version)
        expect(migration_theme.remote_theme.commits_behind).to eq(0)
      end

      it "reverts changes on import failure" do
        theme.remote_theme =
          RemoteTheme.create!(remote_url: repo_url, branch: "main", private_key: "old_key")
        theme.save!

        RemoteTheme
          .any_instance
          .stubs(:update_from_remote)
          .raises(RemoteTheme::ImportError.new("error message"))

        put "/admin/themes/#{theme.id}/source.json",
            params: {
              remote_url: other_repo_url,
              branch: "develop",
            }

        expect(response.status).to eq(422)
        theme.reload
        expect(theme.remote_theme.remote_url).to eq(repo_url)
        expect(theme.remote_theme.branch).to eq("main")
        expect(theme.remote_theme.private_key).to eq("old_key")
      end
    end

    shared_examples "source update not allowed" do
      it "prevents source update with a 404 response" do
        theme.remote_theme = RemoteTheme.create!(remote_url: repo_url)
        theme.save!

        put "/admin/themes/#{theme.id}/source.json", params: { remote_url: other_repo_url }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "source update not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "source update not allowed"
    end
  end

  describe "#show" do
    let(:theme) { Fabricate(:theme) }

    it "allows base_url in setting description" do
      set_subfolder "/community"

      theme.set_field(target: :settings, name: "yaml", value: <<~YAML)
        my_setting:
          default: true
          description: This is a link to %{base_path}/example
      YAML
      theme.save!

      sign_in admin

      get "/admin/themes/#{theme.id}"
      expect(response.status).to eq(200)

      expect(response.parsed_body.dig("theme", "settings", 0, "description")).to eq(
        "This is a link to /community/example",
      )
    end

    it "skips interpolation for unknown variables" do
      set_subfolder "/community"

      theme.set_field(target: :settings, name: "yaml", value: <<~YAML)
        my_setting:
          default: true
          description: Description %{some_mistake}
      YAML
      theme.save!

      sign_in admin

      get "/admin/themes/#{theme.id}"
      expect(response.status).to eq(200)

      expect(response.parsed_body.dig("theme", "settings", 0, "description")).to eq(
        "Description %{some_mistake}",
      )
    end
  end

  describe "with a plugin restricting theme edits" do
    fab!(:theme)
    fab!(:locked_theme) { Fabricate(:theme, name: "Locked theme") }
    fab!(:locked_component) { Fabricate(:theme, name: "Locked component", component: true) }

    let(:plugin) { Plugin::Instance.new }
    let(:modifier) do
      proc do |allowed, _guardian, target|
        allowed && [locked_theme.id, locked_component.id].exclude?(target.id)
      end
    end
    let(:theme_archive) do
      Rack::Test::UploadedFile.new(
        file_from_fixtures("discourse-test-theme.zip", "themes"),
        "application/zip",
      )
    end

    before do
      sign_in(admin)
      plugin.register_modifier(:user_guardian_can_edit_theme, &modifier)
    end

    after do
      DiscoursePluginRegistry.unregister_modifier(plugin, :user_guardian_can_edit_theme, &modifier)
    end

    it "still allows editing other themes" do
      put "/admin/themes/#{theme.id}.json", params: { theme: { name: "Renamed" } }

      expect(response.status).to eq(200)
      expect(theme.reload.name).to eq("Renamed")
    end

    it "blocks changes to a restricted theme" do
      put "/admin/themes/#{locked_theme.id}.json", params: { theme: { name: "Renamed" } }
      expect(response.status).to eq(403)

      put "/admin/themes/#{locked_theme.id}/setting.json", params: { name: "bg", value: "green" }
      expect(response.status).to eq(403)

      put "/admin/themes/#{locked_theme.id}/site-setting.json",
          params: {
            name: "enable_welcome_banner",
            value: false,
          }
      expect(response.status).to eq(403)

      put "/admin/themes/#{locked_theme.id}/source.json", params: { remote_url: repo_url }
      expect(response.status).to eq(403)

      expect(locked_theme.reload.name).to eq("Locked theme")
      expect(locked_theme.theme_site_settings).to be_empty
    end

    it "blocks replacing a restricted theme with an uploaded archive" do
      post "/admin/themes/import.json", params: { bundle: theme_archive, theme_id: locked_theme.id }

      expect(response.status).to eq(403)
      expect(locked_theme.reload.theme_fields).to be_empty
    end

    it "blocks deleting a restricted theme" do
      delete "/admin/themes/#{locked_theme.id}.json"
      expect(response.status).to eq(403)

      delete "/admin/themes/bulk_destroy.json", params: { theme_ids: [theme.id, locked_theme.id] }
      expect(response.status).to eq(403)

      expect(Theme.where(id: [theme.id, locked_theme.id]).count).to eq(2)
    end

    it "blocks including or removing a restricted component" do
      put "/admin/themes/#{theme.id}.json",
          params: {
            theme: {
              child_theme_ids: [locked_component.id],
            },
          }
      expect(response.status).to eq(403)
      expect(theme.reload.child_theme_ids).to be_empty

      put "/admin/themes/#{locked_component.id}.json",
          params: {
            theme: {
              parent_theme_ids: [theme.id],
            },
          }
      expect(response.status).to eq(403)

      component = Fabricate(:theme, component: true)
      theme.add_relative_theme!(:child, locked_component)
      put "/admin/themes/#{theme.id}.json", params: { theme: { child_theme_ids: [component.id] } }
      expect(response.status).to eq(403)
      expect(theme.reload.child_theme_ids).to eq([locked_component.id])

      put "/admin/themes/#{theme.id}.json",
          params: {
            theme: {
              child_theme_ids: [locked_component.id, component.id],
            },
          }
      expect(response.status).to eq(200)
      expect(theme.reload.child_theme_ids).to contain_exactly(locked_component.id, component.id)
    end

    describe "importing a theme that lists components" do
      let(:locked_url) do
        ThemeStore::GitImporter.new("https://github.com/org/locked-component").url
      end
      let(:other_url) { ThemeStore::GitImporter.new("https://github.com/org/other-component").url }
      let!(:other_component) do
        Fabricate(:theme, component: true, remote_theme: RemoteTheme.create!(remote_url: other_url))
      end

      before { locked_component.update!(remote_theme: RemoteTheme.create!(remote_url: locked_url)) }

      def archive(components, component: false)
        dir = Dir.mktmpdir
        FileUtils.mkdir_p(File.join(dir, "listing-theme"))
        File.write(
          File.join(dir, "listing-theme", "about.json"),
          { name: "Listing theme", component:, components: }.to_json,
        )
        Rack::Test::UploadedFile.new(
          Compression::Zip.new.compress(dir, "listing-theme"),
          "application/zip",
        )
      end

      it "blocks including a restricted component in a new theme" do
        expect do
          post "/admin/themes/import.json", params: { bundle: archive([locked_url]) }
        end.not_to change { Theme.count }

        expect(response.status).to eq(403)
        expect(locked_component.reload.parent_theme_ids).to be_empty
      end

      it "blocks including or dropping a restricted component when updating a theme" do
        theme.add_relative_theme!(:child, locked_component)

        post "/admin/themes/import.json",
             params: {
               bundle: archive([]),
               theme_id: theme.id,
               components: "sync",
             }
        expect(response.status).to eq(403)
        expect(theme.reload.child_theme_ids).to eq([locked_component.id])

        other_theme = Fabricate(:theme)
        post "/admin/themes/import.json",
             params: {
               bundle: archive([locked_url]),
               theme_id: other_theme.id,
               components: "merge",
             }
        expect(response.status).to eq(403)
        expect(other_theme.reload.child_theme_ids).to be_empty
      end

      it "blocks dropping a restricted component from a theme the archive turns into a component" do
        theme.add_relative_theme!(:child, locked_component)

        post "/admin/themes/import.json",
             params: {
               bundle: archive([], component: true),
               theme_id: theme.id,
               components: "sync",
             }

        expect(response.status).to eq(403)
        expect(theme.reload.child_theme_ids).to eq([locked_component.id])
      end

      shared_examples "rejecting archive type changes" do |components:|
        it "blocks type changes removing restricted children when replacing an archive" do
          theme.add_relative_theme!(:child, locked_component)

          post "/admin/themes/import.json",
               params: {
                 bundle: archive([], component: true),
                 theme_id: theme.id,
                 components:,
               }

          expect(response.status).to eq(403)
          expect(theme.reload).not_to be_component
          expect(theme.child_theme_ids).to eq([locked_component.id])
        end

        it "blocks type changes removing restricted parents when replacing an archive" do
          component = Fabricate(:theme, component: true)
          locked_theme.add_relative_theme!(:child, component)

          post "/admin/themes/import.json",
               params: {
                 bundle: archive([]),
                 theme_id: component.id,
                 components:,
               }

          expect(response.status).to eq(403)
          expect(component.reload).to be_component
          expect(locked_theme.reload.child_theme_ids).to eq([component.id])
        end
      end

      context "with component updates disabled" do
        include_examples "rejecting archive type changes", components: "none"
      end

      context "when merging components" do
        include_examples "rejecting archive type changes", components: "merge"
      end

      context "when synchronizing components" do
        include_examples "rejecting archive type changes", components: "sync"
      end

      it "blocks including a restricted component in a theme imported from a repository" do
        repo =
          setup_git_repo(
            "about.json" => { name: "Listing theme", components: [locked_url] }.to_json,
          )
        remote = MockGitImporter.register("https://github.com/org/listing-theme.git", repo)

        expect { post "/admin/themes/import.json", params: { remote: } }.not_to change {
          Theme.count
        }

        expect(response.status).to eq(403)
        expect(locked_component.reload.parent_theme_ids).to be_empty
      end

      it "blocks including a restricted component when finishing a placeholder" do
        listing_repo =
          setup_git_repo(
            "about.json" => { name: "Listing theme", components: [locked_url] }.to_json,
          )
        listing_url =
          MockGitImporter.register("https://github.com/org/listing-placeholder.git", listing_repo)
        theme.update!(remote_theme: RemoteTheme.create!(remote_url: listing_url))

        put "/admin/themes/#{theme.id}.json", params: { theme: { remote_update: true } }

        expect(response.status).to eq(403)
        expect(theme.reload.child_theme_ids).to be_empty
        expect(theme.remote_theme).to be_placeholder
      ensure
        FileUtils.rm_rf(listing_repo) if listing_repo
      end

      it "only drops components from the imported theme when syncing" do
        other_theme = Fabricate(:theme)
        theme.add_relative_theme!(:child, other_component)
        other_theme.add_relative_theme!(:child, other_component)

        post "/admin/themes/import.json",
             params: {
               bundle: archive([]),
               theme_id: theme.id,
               components: "sync",
             }

        expect(response.status).to eq(201)
        expect(theme.reload.child_theme_ids).to be_empty
        expect(other_theme.reload.child_theme_ids).to eq([other_component.id])
      end
    end

    it "blocks type changes removing restricted children when changing source" do
      theme.update!(remote_theme: RemoteTheme.create!(remote_url: repo_url, local_version: "abc"))
      theme.add_relative_theme!(:child, locked_component)
      replacement_repo =
        setup_git_repo("about.json" => { name: "Component", component: true }.to_json)
      replacement_url =
        MockGitImporter.register("https://github.com/org/replacement.git", replacement_repo)

      put "/admin/themes/#{theme.id}/source.json", params: { remote_url: replacement_url }

      expect(response.status).to eq(403)
      expect(theme.reload).not_to be_component
      expect(theme.child_theme_ids).to eq([locked_component.id])
      expect(theme.remote_theme.remote_url).to eq(repo_url)
    ensure
      FileUtils.rm_rf(replacement_repo) if replacement_repo
    end

    it "blocks type changes removing restricted parents when changing source" do
      component =
        Fabricate(
          :theme,
          component: true,
          remote_theme: RemoteTheme.create!(remote_url: repo_url, local_version: "abc"),
        )
      locked_theme.add_relative_theme!(:child, component)
      replacement_repo = setup_git_repo("about.json" => { name: "Theme" }.to_json)
      replacement_url =
        MockGitImporter.register("https://github.com/org/replacement.git", replacement_repo)

      put "/admin/themes/#{component.id}/source.json", params: { remote_url: replacement_url }

      expect(response.status).to eq(403)
      expect(component.reload).to be_component
      expect(locked_theme.reload.child_theme_ids).to eq([component.id])
      expect(component.remote_theme.remote_url).to eq(repo_url)
    ensure
      FileUtils.rm_rf(replacement_repo) if replacement_repo
    end

    it "blocks dropping a restricted theme's relations by switching or deleting the other side" do
      component = Fabricate(:theme, component: true)
      locked_theme.add_relative_theme!(:child, component)

      put "/admin/themes/#{component.id}.json", params: { theme: { component: false } }
      expect(response.status).to eq(403)

      delete "/admin/themes/#{component.id}.json"
      expect(response.status).to eq(403)

      delete "/admin/themes/bulk_destroy.json", params: { theme_ids: [component.id] }
      expect(response.status).to eq(403)

      theme.add_relative_theme!(:child, locked_component)
      put "/admin/themes/#{theme.id}.json", params: { theme: { component: true } }
      expect(response.status).to eq(403)

      expect(component.reload).to be_component
      expect(locked_theme.reload.child_theme_ids).to eq([component.id])
      expect(theme.reload.child_theme_ids).to eq([locked_component.id])
    end
  end
end
