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

  describe "#generate_key_pair" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "generates 4096-bit RSA key pairs" do
        post "/admin/themes/generate_key_pair.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["private_key"]).to eq(nil)
        expect(json["public_key"]).to include("ssh-rsa ")
        private_key = Discourse.redis.get("ssh_key_#{json["public_key"]}")
        expect(OpenSSL::PKey::RSA.new(private_key).n.num_bits).to eq(4096)
        expect(SSHKey.new(private_key).ssh_public_key).to eq(json["public_key"])
      end
    end

    shared_examples "key pair generation not allowed" do
      it "prevents key pair generation with a 404 response" do
        post "/admin/themes/generate_key_pair.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "key pair generation not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "key pair generation not allowed"
    end
  end

  describe "#upload_asset" do
    let(:file) { file_from_fixtures("fake.woff2", "woff2") }
    let(:filename) { File.basename(file) }
    let(:upload) { Rack::Test::UploadedFile.new(file) }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "can create a theme upload" do
        post "/admin/themes/upload_asset.json", params: { file: upload }
        expect(response.status).to eq(201)

        upload = Upload.find_by(original_filename: filename)

        expect(upload.id).not_to be_nil
        expect(response.parsed_body["upload_id"]).to eq(upload.id)
      end

      context "when trying to upload an existing file" do
        let(:uploaded_file) { Upload.find_by(original_filename: filename) }
        let(:response_json) { response.parsed_body }

        it "reuses the original upload" do
          post "/admin/themes/upload_asset.json", params: { file: upload }
          expect(response.status).to eq(201)
          expect(response_json["upload_id"]).to eq(uploaded_file.id)
        end
      end
    end

    shared_examples "theme asset upload not allowed" do
      it "prevents theme asset upload with a 404 response" do
        expect do
          post "/admin/themes/upload_asset.json", params: { file: upload }
        end.not_to change { Upload.count }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "theme asset upload not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "theme asset upload not allowed"
    end
  end

  describe "#export" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "exports correctly" do
        theme = Fabricate(:theme, name: "Awesome Theme")
        theme.set_field(target: :common, name: :scss, value: ".body{color: black;}")
        theme.set_field(target: :desktop, name: :after_header, value: "<b>test</b>")
        theme.set_field(
          target: :extra_js,
          name: "discourse/controller/blah",
          value: 'console.log("test");',
        )
        theme.save!

        get "/admin/customize/themes/#{theme.id}/export"
        expect(response.status).to eq(200)

        # Save the output in a temp file (automatically cleaned up)
        file = Tempfile.new("archive.zip")
        file.write(response.body)
        file.rewind
        uploaded_file = Rack::Test::UploadedFile.new(file.path, "application/zip")

        # Now import it again
        expect do
          post "/admin/themes/import.json", params: { theme: uploaded_file }
          expect(response.status).to eq(201)
        end.to change { Theme.count }.by(1)

        json = response.parsed_body

        expect(json["theme"]["name"]).to eq("Awesome Theme")
        expect(json["theme"]["theme_fields"].length).to eq(4)
      end
    end

    shared_examples "theme export not allowed" do
      it "prevents theme export with a 404 response" do
        theme = Fabricate(:theme, name: "Awesome Theme")

        get "/admin/customize/themes/#{theme.id}/export"

        expect(response.status).to eq(404)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "theme export not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "theme export not allowed"
    end
  end

  describe "#import" do
    let(:theme_archive) do
      Rack::Test::UploadedFile.new(
        file_from_fixtures("discourse-test-theme.zip", "themes"),
        "application/zip",
      )
    end

    let(:image) { file_from_fixtures("logo.png") }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      context "when theme allowlist mode is enabled" do
        subject(:import_theme) do
          post "/admin/themes/import.json", params: { remote: "    #{remote_url}       " }
        end

        let(:remote_url) { repo_url }

        before do
          global_setting :allowed_theme_repos,
                         "https://github.com/discourse/discourse-brand-header.git"
        end

        context "when the repository is on the allowlist" do
          it "adds the imported theme to the allowlist", :aggregate_failures do
            expect { import_theme }.to change { Theme.allowed_remote_theme_ids.length }.from(0).to(
              1,
            )
            expect(response).to have_http_status(:created)
          end
        end

        context "when the repository is not on the allowlist" do
          let(:remote_url) { "https://bad.com/discourse/discourse-brand-header.git" }

          it "rejects the import", :aggregate_failures do
            import_theme

            expect(response).to have_http_status(:forbidden)
            expect(response.parsed_body["errors"]).to include(
              I18n.t("themes.import_error.not_allowed_theme", repo: remote_url),
            )
          end
        end
      end

      it "can import a theme from Git" do
        RemoteTheme.stubs(:import_theme).returns(Fabricate(:theme))
        post "/admin/themes/import.json",
             params: {
               remote: "    https://github.com/discourse/discourse-brand-header.git       ",
             }

        expect(response.status).to eq(201)
      end

      it "responds with suitable error message when a migration fails" do
        repo_path =
          setup_git_repo(
            "about.json" => { name: "test theme" }.to_json,
            "settings.yaml" => "boolean_setting: true",
            "migrations/settings/0001-some-migration.js" => <<~JS,
            export default function migrate(settings) {
              settings.set("unknown_setting", "dsad");
              return settings;
            }
          JS
          )

        repo_url = MockGitImporter.register("https://example.com/initial_repo.git", repo_path)

        post "/admin/themes/import.json", params: { remote: repo_url }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t(
            "themes.import_error.migrations.unknown_setting_returned_by_migration",
            name: "0001-some-migration",
            setting_name: "unknown_setting",
          ),
        )
      end

      it "returns 422 for a nonexistent remote theme" do
        post "/admin/themes/import.json", params: { remote: "non-existent" }

        expect(response.status).to eq(422)
      end

      it "returns 422 for an excessively long remote URL" do
        post "/admin/themes/import.json", params: { remote: "https://#{"a" * 10_000}.com" }

        expect(response.status).to eq(422)
      end

      it "can lookup a private key by public key" do
        Discourse.redis.setex("ssh_key_abcdef", 1.hour, "rsa private key")

        post "/admin/themes/import.json",
             params: {
               remote: "    #{repo_url}       ",
               public_key: "abcdef",
             }

        expect(RemoteTheme.last.private_key).to eq("rsa private key")

        expect(response.status).to eq(201)
      end

      it "can fail if theme is not accessible" do
        post "/admin/themes/import.json",
             params: {
               remote: "git@github.com:discourse/discourse-inexistent-theme.git",
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(I18n.t("themes.import_error.git"))
      end

      it "can force install theme" do
        post "/admin/themes/import.json",
             params: {
               remote: "git@github.com:discourse/discourse-inexistent-theme.git",
               force: true,
             }

        expect(response.status).to eq(201)
        expect(response.parsed_body["theme"]["name"]).to eq("discourse-inexistent-theme")
      end

      it "creates a private theme placeholder without cloning the repository" do
        Discourse.redis.setex("ssh_key_public_key", 1.hour, "private_key")

        expect do
          post "/admin/themes/import.json",
               params: {
                 remote: "git@github.com:discourse/private-theme.git",
                 branch: "main",
                 public_key: "public_key",
                 placeholder: true,
               }
        end.to change { Theme.count }.by(1).and change { RemoteTheme.count }.by(1)

        expect(response.status).to eq(201)
        remote_theme = Theme.last.remote_theme
        expect(remote_theme.attributes.slice("remote_url", "branch", "private_key")).to eq(
          "remote_url" => "git@github.com:discourse/private-theme.git",
          "branch" => "main",
          "private_key" => "private_key",
        )
      end

      it "creates a private component placeholder" do
        Discourse.redis.setex("ssh_key_public_key", 1.hour, "private_key")

        post "/admin/themes/import.json",
             params: {
               remote: "git@github.com:discourse/private-component.git",
               public_key: "public_key",
               placeholder: true,
               component: true,
             }

        expect(response.status).to eq(201)
        expect(Theme.last.component).to eq(true)
      end

      it "can force install a component" do
        post "/admin/themes/import.json",
             params: {
               remote: "git@github.com:discourse/discourse-inexistent-component.git",
               force: true,
               component: true,
             }

        expect(response.status).to eq(201)
        expect(Theme.last.component).to eq(true)
      end

      it "rolls back the remote theme when placeholder creation fails" do
        Discourse.redis.setex("ssh_key_public_key", 1.hour, "private_key")
        Theme.stubs(:create!).raises(ActiveRecord::RecordInvalid.new(Theme.new))

        expect do
          post "/admin/themes/import.json",
               params: {
                 remote: "git@github.com:discourse/private-theme.git",
                 public_key: "public_key",
                 placeholder: true,
               }
        end.not_to change { RemoteTheme.count }

        expect(response.status).to eq(422)
      end

      it "fails to import with an error if uploads are not allowed" do
        SiteSetting.theme_authorized_extensions = "nothing"

        expect do
          post "/admin/themes/import.json", params: { theme: theme_archive }
        end.not_to change { Theme.count }

        expect(response.status).to eq(422)
      end

      it "imports a theme from an archive" do
        _existing_theme = Fabricate(:theme, name: "Header Icons")

        expect do post "/admin/themes/import.json", params: { theme: theme_archive } end.to change {
          Theme.count
        }.by(1)
        expect(response.status).to eq(201)
        json = response.parsed_body

        expect(json["theme"]["name"]).to eq("Header Icons")
        expect(json["theme"]["theme_fields"].length).to eq(7)
        expect(json["theme"]["auto_update"]).to eq(false)
        expect(UserHistory.where(action: UserHistory.actions[:change_theme]).count).to eq(1)
      end

      it "updates an existing theme from an archive by id" do
        # Used by theme CLI
        _existing_theme = Fabricate(:theme, name: "Header Icons")
        other_existing_theme = Fabricate(:theme, name: "Some other name")

        messages =
          MessageBus.track_publish("/file-change") do
            expect do
              post "/admin/themes/import.json",
                   params: {
                     bundle: theme_archive,
                     theme_id: other_existing_theme.id,
                   }

              expect(response.status).to eq(201)
            end.not_to change { Theme.count }
          end

        json = response.parsed_body

        # Ensure only one refresh message is sent.
        # More than 1 is wasteful, and can trigger unusual race conditions in the client
        # If this test fails, it probably means `theme.save` is being called twice - check any 'autosave' relations
        expect(messages.count).to eq(1)

        expect(json["theme"]["name"]).to eq("Some other name")
        expect(json["theme"]["id"]).to eq(other_existing_theme.id)
        expect(json["theme"]["theme_fields"].length).to eq(7)
        expect(UserHistory.where(action: UserHistory.actions[:change_theme]).count).to eq(1)
      end

      it "does not run migrations when importing a theme from an archive and `skip_settings_migrations` params is present" do
        other_existing_theme = Fabricate(:theme, name: "Some other name")

        post "/admin/themes/import.json",
             params: {
               bundle: theme_archive,
               theme_id: other_existing_theme.id,
               skip_migrations: true,
             }

        expect(response.status).to eq(201)
        expect(other_existing_theme.theme_settings_migrations.exists?).to eq(false)
      end

      it "creates a new theme when id specified as nil" do
        # Used by theme CLI
        existing_theme = Fabricate(:theme, name: "Header Icons")

        expect do
          post "/admin/themes/import.json", params: { bundle: theme_archive, theme_id: nil }
        end.to change { Theme.count }.by(1)
        expect(response.status).to eq(201)
        json = response.parsed_body

        expect(json["theme"]["name"]).to eq("Header Icons")
        expect(json["theme"]["id"]).not_to eq(existing_theme.id)
        expect(json["theme"]["theme_fields"].length).to eq(7)
        expect(json["theme"]["auto_update"]).to eq(false)
        expect(UserHistory.where(action: UserHistory.actions[:change_theme]).count).to eq(1)
      end

      context "with registered user_guardian_can_create_theme" do
        after { DiscoursePluginRegistry.reset! }

        it "doesn't allow importing a theme if the modifier returns false" do
          plugin_instance = Plugin::Instance.new
          can_create = true

          plugin_instance.register_modifier(:user_guardian_can_create_theme) do |val, guardian|
            expect(guardian.user).to eq(admin)
            can_create
          end

          RemoteTheme.stubs(:import_theme).returns(Fabricate(:theme))
          post "/admin/themes/import.json",
               params: {
                 remote: "https://github.com/discourse/discourse-brand-header.git",
               }
          expect(response.status).to eq(201)
          json = response.parsed_body
          expect(json["theme"]).to be_present

          can_create = false

          expect do
            post "/admin/themes/import.json",
                 params: {
                   remote: "https://github.com/discourse/discourse-brand-header-2.git",
                 }
          end.not_to change { Theme.count }
          expect(response.status).to eq(403)
        end
      end
    end

    shared_examples "theme import not allowed" do
      it "prevents theme import with a 404 response" do
        post "/admin/themes/import.json", params: { theme: theme_archive }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "theme import not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "theme import not allowed"
    end

    context "with a plugin restricting theme edits" do
      fab!(:theme)
      fab!(:locked_theme) { Fabricate(:theme, name: "Locked theme") }
      fab!(:locked_component) { Fabricate(:theme, name: "Locked component", component: true) }

      let(:plugin) { Plugin::Instance.new }
      let(:modifier) do
        proc do |allowed, _guardian, target|
          allowed && [locked_theme.id, locked_component.id].exclude?(target.id)
        end
      end

      before do
        sign_in(admin)
        plugin.register_modifier(:user_guardian_can_edit_theme, &modifier)
      end

      after do
        DiscoursePluginRegistry.unregister_modifier(
          plugin,
          :user_guardian_can_edit_theme,
          &modifier
        )
      end

      it "blocks replacing a restricted theme with an uploaded archive" do
        post "/admin/themes/import.json",
             params: {
               bundle: theme_archive,
               theme_id: locked_theme.id,
             }

        expect(response.status).to eq(403)
        expect(locked_theme.reload.theme_fields).to be_empty
      end

      describe "importing a theme that lists components" do
        let(:locked_url) do
          ThemeStore::GitImporter.new("https://github.com/org/locked-component").url
        end
        let(:other_url) do
          ThemeStore::GitImporter.new("https://github.com/org/other-component").url
        end
        let!(:other_component) do
          Fabricate(
            :theme,
            component: true,
            remote_theme: RemoteTheme.create!(remote_url: other_url),
          )
        end

        before do
          locked_component.update!(remote_theme: RemoteTheme.create!(remote_url: locked_url))
        end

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
    end
  end

  describe "#index" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "identifies the locale of the embedded translation rows" do
        SiteSetting.allowed_user_locales = "all"
        theme = Fabricate(:theme)
        theme.set_field(target: :translations, name: "en", value: "en:\n  greeting: Hello\n")
        theme.set_field(target: :translations, name: "fr", value: "fr:\n  greeting: Bonjour\n")
        theme.save!

        get "/admin/themes.json"
        row = response.parsed_body["themes"].find { |entry| entry["id"] == theme.id }
        expect(row["translations_locale"]).to eq("en")
        expect(row["translations"]).to include(include("key" => "greeting", "value" => "Hello"))

        admin.update!(locale: "fr")
        get "/admin/themes.json"
        row = response.parsed_body["themes"].find { |entry| entry["id"] == theme.id }
        expect(row["translations_locale"]).to eq("fr")
        expect(row["translations"]).to include(include("key" => "greeting", "value" => "Bonjour"))
      end

      it "correctly returns themes" do
        ColorScheme.destroy_all
        Theme.not_system.destroy_all

        theme = Fabricate(:theme)
        theme.set_field(target: :common, name: :scss, value: ".body{color: black;}")
        theme.set_field(target: :desktop, name: :after_header, value: "<b>test</b>")

        theme.set_field(
          target: :migrations,
          name: "0001-some-migration",
          value: "export default function migrate(settings) { return settings; }",
        )

        theme.remote_theme =
          RemoteTheme.new(
            remote_url: "awesome.git",
            remote_version: "7",
            local_version: "8",
            remote_updated_at: Time.zone.now,
          )

        theme.save!

        get "/admin/themes.json"

        expect(response.status).to eq(200)

        json = response.parsed_body

        theme_json = json["themes"].find { |t| t["id"] == theme.id }
        expect(theme_json["theme_fields"].length).to eq(3)

        expect(
          theme_json["theme_fields"].find { |theme_field| theme_field["target"] == "migrations" }[
            "migrated"
          ],
        ).to eq(false)

        expect(theme_json["remote_theme"]["remote_version"]).to eq("7")
      end

      it "does not result in N+1 queries" do
        # warmup
        get "/admin/themes.json"
        expect(response.status).to eq(200)

        theme = Fabricate(:theme, color_scheme: Fabricate(:color_scheme))
        Fabricate(
          :theme_field,
          target_id: Theme.targets[:translations],
          theme: theme,
          name: "en",
          value:
            "en:\n  theme_metadata:\n    description: \"A simple, beautiful theme that improves the out of the box experience for Discourse sites.\"\n  topic_pinned: \"Pinned\"\n  topic_hot: \"Hot\"\n  user_replied: \"replied\"\n  user_posted: \"posted\"\n  user_updated: \"updated\"\n",
        )
        first_request_queries =
          track_sql_queries do
            get "/admin/themes.json"
            expect(response.status).to eq(200)
          end

        theme_2 = Fabricate(:theme, color_scheme: Fabricate(:color_scheme))
        Fabricate(
          :theme_field,
          target_id: Theme.targets[:translations],
          theme: theme_2,
          name: "en",
          value:
            "en:\n  theme_metadata:\n    description: \"A simple, beautiful theme that improves the out of the box experience for Discourse sites.\"\n  topic_pinned: \"Pinned\"\n  topic_hot: \"Hot\"\n  user_replied: \"replied\"\n  user_posted: \"posted\"\n  user_updated: \"updated\"\n",
        )
        second_request_queries =
          track_sql_queries do
            get "/admin/themes.json"
            expect(response.status).to eq(200)
          end

        expect(first_request_queries.count).to eq(second_request_queries.count)
      end

      it "includes color schemes in the `extras` object of the response body" do
        base =
          Fabricate(
            :color_scheme,
            color_scheme_colors: [
              Fabricate(:color_scheme_color, name: "newcolor1", hex: "fafafa"),
              Fabricate(:color_scheme_color, name: "newcolor2", hex: "afafaf"),
            ],
          )
        copy1 = Fabricate(:color_scheme, base_scheme_id: base.id)
        copy2 = Fabricate(:color_scheme, base_scheme_id: base.id)

        get "/admin/themes.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body["extras"]["color_schemes"].map { |cs| cs["id"] }).to include(
          base.id,
          copy1.id,
          copy2.id,
        )
      end
    end

    it "allows themes and components to be edited" do
      sign_in(admin)
      theme = Fabricate(:theme, name: "Awesome Theme")
      component = Fabricate(:theme, name: "Awesome component", component: true)

      get "/admin/customize/themes/#{theme.id}/common/scss/edit"
      expect(response.status).to eq(200)

      get "/admin/customize/components/#{component.id}/common/scss/edit"
      expect(response.status).to eq(200)
    end

    shared_examples "themes inaccessible" do
      it "denies access with a 404 response" do
        get "/admin/themes.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "themes inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "themes inaccessible"
    end
  end

  describe "#create" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "creates a theme and theme fields" do
        post "/admin/themes.json",
             params: {
               theme: {
                 name: "my test name",
                 theme_fields: [name: "scss", target: "common", value: "body{color: red;}"],
               },
             }

        expect(response.status).to eq(201)

        json = response.parsed_body

        expect(json["theme"]["theme_fields"].length).to eq(1)
        expect(UserHistory.where(action: UserHistory.actions[:change_theme]).count).to eq(1)
      end

      it "can set a theme to default" do
        post "/admin/themes.json", params: { theme: { name: "my test name", default: "true" } }

        expect(response.status).to eq(201)

        json = response.parsed_body
        expect(json["theme"]["default"]).to eq(true)
      end

      context "when creating a theme field with an invalid target" do
        it "errors" do
          post "/admin/themes.json",
               params: {
                 theme: {
                   name: "my test name",
                   theme_fields: [name: "scss", target: "blah", value: "body{color: red;}"],
                 },
               }

          expect(response.status).to eq(400)

          json = response.parsed_body
          expect(json["errors"]).to include("Unknown target blah passed to set field")
        end
      end

      context "when creating a theme field with an invalid type" do
        it "errors" do
          post "/admin/themes.json",
               params: {
                 theme: {
                   name: "my test name",
                   theme_fields: [name: "blahblah", target: "common", value: "body{color: red;}"],
                 },
               }

          expect(response.status).to eq(400)

          json = response.parsed_body
          expect(json["errors"]).to include(
            "No type could be guessed for field blahblah for target common",
          )
        end
      end

      context "with registered user_guardian_can_create_theme" do
        after { DiscoursePluginRegistry.reset! }

        it "doesn't allow theme creation if the modifier returns false" do
          plugin_instance = Plugin::Instance.new
          can_create = true

          plugin_instance.register_modifier(:user_guardian_can_create_theme) do |val, guardian|
            expect(guardian.user).to eq(admin)
            can_create
          end

          post "/admin/themes.json",
               params: {
                 theme: {
                   name: "my test name",
                   theme_fields: [name: "scss", target: "common", value: "body{color: red;}"],
                 },
               }
          expect(response.status).to eq(201)
          json = response.parsed_body
          expect(json["theme"]).to be_present

          can_create = false

          expect do
            post "/admin/themes.json",
                 params: {
                   theme: {
                     name: "my test name 2",
                     theme_fields: [name: "scss", target: "common", value: "body{color: red;}"],
                   },
                 }
          end.not_to change { Theme.count }
          expect(response.status).to eq(403)
        end
      end
    end

    shared_examples "theme creation not allowed" do
      it "prevents creation with a 404 response" do
        expect do
          post "/admin/themes.json",
               params: {
                 theme: {
                   name: "my test name",
                   theme_fields: [name: "scss", target: "common", value: "body{color: red;}"],
                 },
               }
        end.not_to change { Theme.count }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "theme creation not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "theme creation not allowed"
    end

    context "when theme allowlist mode is enabled" do
      before do
        global_setting :allowed_theme_repos, "  https://magic.com/repo.git, https://x.com/git"
      end

      it "prevents theme creation with 404 error" do
        expect do
          post "/admin/themes.json", params: { theme: { name: "my test name" } }
        end.not_to change { Theme.count }

        expect(response.status).to eq(404)
      end
    end
  end

  describe "#update" do
    context "when logged in as an admin" do
      fab!(:theme)

      before { sign_in(admin) }

      it "returns the right response when an invalid id is given" do
        put "/admin/themes/99999.json"

        expect(response.status).to eq(400)
      end

      context "after a settings migration leaves the settings field unbaked" do
        before do
          Dir.mktmpdir("theme-settings-migration") do |directory|
            File.write("#{directory}/about.json", { name: "Migrated settings" }.to_json)
            File.write("#{directory}/settings.yml", "enabled: true\n")
            FileUtils.mkdir_p("#{directory}/migrations/settings")
            File.write(
              "#{directory}/migrations/settings/0001-disable.js",
              "export default function migrate(settings) { settings.set('enabled', false); return settings; }",
            )
            @migrated_theme = RemoteTheme.import_theme_from_directory(directory)
          end
          expect(@migrated_theme.settings_field.reload.value_baked).to be_nil
        end

        it "reports invalid YAML without failing the request" do
          put "/admin/themes/#{@migrated_theme.id}.json",
              params: {
                theme: {
                  theme_fields: [{ target: "settings", name: "yaml", value: "enabled: [" }],
                },
              }

          expect(response.status).to eq(200)
          expect(@migrated_theme.reload.settings_field.error).to be_present
        end

        it "does not expose defaults that violate their constraints" do
          put "/admin/themes/#{@migrated_theme.id}.json",
              params: {
                theme: {
                  theme_fields: [
                    {
                      target: "settings",
                      name: "yaml",
                      value:
                        "enabled: true\nnew_limit:\n  type: integer\n  default: 20\n  max: 10\n",
                    },
                  ],
                },
              }

          expect(response.status).to eq(200)
          expect(@migrated_theme.reload.settings_field.error).to be_present
          expect(@migrated_theme.settings).not_to have_key(:new_limit)
        end
      end

      it "updates object settings alongside theme attributes" do
        theme.set_field(
          target: :settings,
          name: "yaml",
          value: File.read(file_from_fixtures("translatable_objects.yaml", "theme_settings")),
        )
        theme.save!
        objects = theme.settings[:resource_sections].value
        objects[0]["title"] = "Updated resources"

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                name: "Renamed",
                settings: {
                  resource_sections: objects.to_json,
                },
              },
            }

        expect(response.status).to eq(200)
        expect(theme.reload.name).to eq("Renamed")
        expect(theme.settings[:resource_sections].value[0]["title"]).to eq("Updated resources")
        expect(
          theme.object_translation_defaults.dig("resource_sections.getting_started.title", :text),
        ).to eq("Updated resources")
      end

      it "can change default theme" do
        SiteSetting.default_theme_id = -1

        put "/admin/themes/#{theme.id}.json", params: { id: theme.id, theme: { default: true } }

        expect(response.status).to eq(200)
        expect(SiteSetting.default_theme_id).to eq(theme.id)
      end

      it "can set system theme as default" do
        theme.update_columns(id: -10)
        SiteSetting.default_theme_id = -1

        put "/admin/themes/#{theme.id}.json", params: { id: theme.id, theme: { default: true } }

        expect(response.status).to eq(200)
        expect(SiteSetting.default_theme_id).to eq(theme.id)
      end

      it "can unset default theme" do
        SiteSetting.default_theme_id = theme.id

        put "/admin/themes/#{theme.id}.json", params: { theme: { default: false } }

        expect(response.status).to eq(200)
        expect(SiteSetting.default_theme_id).to eq(-1)
      end

      context "when theme allowlist mode is enabled" do
        before do
          global_setting :allowed_theme_repos, "  https://magic.com/repo.git, https://x.com/git"
        end

        it "unconditionally bans theme_fields from updating" do
          r = RemoteTheme.create!(remote_url: "https://magic.com/repo.git")
          theme.update!(remote_theme_id: r.id)

          put "/admin/themes/#{theme.id}.json",
              params: {
                theme: {
                  name: "my test name",
                  theme_fields: [
                    { name: "scss", target: "common", value: "" },
                    { name: "scss", target: "desktop", value: "body{color: blue;}" },
                  ],
                },
              }

          expect(response.status).to eq(403)
        end
      end

      it "updates a theme" do
        theme.set_field(target: :common, name: :scss, value: ".body{color: black;}")
        theme.save

        child_theme = Fabricate(:theme, component: true)

        upload =
          UploadCreator.new(file_from_fixtures("logo.png"), "logo.png").create_for(
            Discourse.system_user.id,
          )

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                child_theme_ids: [child_theme.id],
                name: "my test name",
                theme_fields: [
                  { name: "scss", target: "common", value: "" },
                  { name: "scss", target: "desktop", value: "body{color: blue;}" },
                  { name: "bob", target: "common", value: "", type_id: 2, upload_id: upload.id },
                ],
              },
            }

        expect(response.status).to eq(200)

        json = response.parsed_body

        expect(json["theme"]["theme_fields"].length).to eq(2)
        expect(json["theme"]["child_themes"].length).to eq(1)
        expect(UserHistory.where(action: UserHistory.actions[:change_theme]).count).to eq(1)
      end

      it "only allows to update certain fields for system themes" do
        theme.update_columns(id: -10)
        child_theme = Fabricate(:theme, component: true)
        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                child_theme_ids: [child_theme.id],
                color_scheme_id: 1,
                user_selectable: true,
              },
            }
        expect(response.status).to eq(200)
        expect(theme.reload.user_selectable).to be true
        expect(theme.child_theme_ids).to eq([child_theme.id])
        expect(theme.color_scheme_id).to eq(1)

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                child_theme_ids: [child_theme.id],
                name: "my test name",
                user_selectable: false,
                theme_fields: [
                  { name: "scss", target: "common", value: "" },
                  { name: "scss", target: "desktop", value: "body{color: blue;}" },
                ],
              },
            }
        expect(response.status).to eq(403)
        expect(theme.reload.user_selectable).to be true
      end

      it "prevents theme update when using ember css selectors" do
        child_theme = Fabricate(:theme, component: true)

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                child_theme_ids: [child_theme.id],
                name: "my test name",
                theme_fields: [
                  { name: "scss", target: "common", value: "" },
                  { name: "scss", target: "desktop", value: ".ember-view{color: blue;}" },
                ],
              },
            }

        expect(response.status).to eq(200)

        json = response.parsed_body

        fields = json["theme"]["theme_fields"].sort { |a, b| a["value"] <=> b["value"] }
        expect(fields[0]["error"]).to eq(I18n.t("themes.ember_selector_error"))

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                child_theme_ids: [child_theme.id],
                name: "my test name",
                theme_fields: [
                  { name: "scss", target: "common", value: "" },
                  { name: "scss", target: "desktop", value: "#ember392{color: blue;}" },
                ],
              },
            }

        expect(response.status).to eq(200)
        json = response.parsed_body

        fields = json["theme"]["theme_fields"].sort { |a, b| a["value"] <=> b["value"] }
        expect(fields[0]["error"]).to eq(I18n.t("themes.ember_selector_error"))
      end

      it "blocks remote theme fields from being locally edited" do
        r = RemoteTheme.create!(remote_url: "https://magic.com/repo.git")
        theme.update!(remote_theme_id: r.id)

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                theme_fields: [
                  { name: "scss", target: "common", value: "" },
                  { name: "header", target: "common", value: "filename.jpg", upload_id: 4 },
                ],
              },
            }

        expect(response.status).to eq(403)
      end

      it "creates new theme fields" do
        expect(theme.theme_fields.count).to eq(0)

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                theme_fields: [{ name: "scss", target: "common", value: "test" }],
              },
            }

        expect(response.status).to eq(200)
        theme.reload
        expect(theme.theme_fields.count).to eq(1)
        theme_field = theme.theme_fields.first
        expect(theme_field.name).to eq("scss")
        expect(theme_field.target_id).to eq(Theme.targets[:common])
        expect(theme_field.value).to eq("test")
      end

      it "doesn't create theme fields when they don't pass validation" do
        expect(theme.theme_fields.count).to eq(0)

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                theme_fields: [
                  { name: "scss", target: "common", value: "Na " * 1024**2 + "Batman!" },
                ],
              },
            }

        expect(response.status).to eq(422)
        json = JSON.parse(response.body)
        expect(json["errors"].first).to include("Value is too long")
      end

      it "allows zip-imported theme fields to be locally edited" do
        r = RemoteTheme.create!(remote_url: "")
        theme.update!(remote_theme_id: r.id)

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                theme_fields: [
                  { name: "scss", target: "common", value: "" },
                  { name: "header", target: "common", value: "filename.jpg", upload_id: 4 },
                ],
              },
            }

        expect(response.status).to eq(200)
      end

      it "updates a child theme" do
        child_theme = Fabricate(:theme, component: true)
        put "/admin/themes/#{child_theme.id}.json",
            params: {
              theme: {
                parent_theme_ids: [theme.id],
              },
            }
        expect(child_theme.parent_themes).to eq([theme])
      end

      it "can update translations" do
        theme.set_field(
          target: :translations,
          name: :en,
          value: { en: { somegroup: { somestring: "defaultstring" } } }.deep_stringify_keys.to_yaml,
        )
        theme.save!

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                translations: {
                  "somegroup.somestring" => "overriddenstring",
                },
              },
            }

        # Response correct
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["theme"]["translations"][0]["value"]).to eq("overriddenstring")

        # Database correct
        theme.reload
        expect(theme.theme_translation_overrides.count).to eq(1)
        expect(theme.theme_translation_overrides.first.translation_key).to eq(
          "somegroup.somestring",
        )

        # Set back to default
        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                translations: {
                  "somegroup.somestring" => "defaultstring",
                },
              },
            }
        # Response correct
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["theme"]["translations"][0]["value"]).to eq("defaultstring")

        # Database correct
        theme.reload
        expect(theme.theme_translation_overrides.count).to eq(0)
      end

      it "checking for updates saves the remote_theme record" do
        theme.remote_theme =
          RemoteTheme.create!(
            remote_url: "http://discourse.org",
            remote_version: "a",
            local_version: "a",
            commits_behind: 0,
          )
        theme.save!
        ThemeStore::GitImporter.any_instance.stubs(:import!)
        ThemeStore::GitImporter.any_instance.stubs(:commits_since).returns(["b", 1])

        put "/admin/themes/#{theme.id}.json", params: { theme: { remote_check: true } }
        theme.reload
        expect(theme.remote_theme.remote_version).to eq("b")
        expect(theme.remote_theme.commits_behind).to eq(1)
      end

      it "can disable component" do
        child = Fabricate(:theme, component: true)

        put "/admin/themes/#{child.id}.json", params: { theme: { enabled: false } }
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["theme"]["enabled"]).to eq(false)
        expect(
          UserHistory.where(
            context: child.id.to_s,
            action: UserHistory.actions[:disable_theme_component],
          ).size,
        ).to eq(1)
        expect(json["theme"]["disabled_by"]["id"]).to eq(admin.id)
      end

      it "enabling/disabling a component creates the correct staff action log" do
        child = Fabricate(:theme, component: true)
        UserHistory.destroy_all

        put "/admin/themes/#{child.id}.json", params: { theme: { enabled: false } }
        expect(response.status).to eq(200)

        expect(
          UserHistory.where(
            context: child.id.to_s,
            action: UserHistory.actions[:disable_theme_component],
          ).size,
        ).to eq(1)
        expect(
          UserHistory.where(
            context: child.id.to_s,
            action: UserHistory.actions[:enable_theme_component],
          ).size,
        ).to eq(0)

        put "/admin/themes/#{child.id}.json", params: { theme: { enabled: true } }
        expect(response.status).to eq(200)
        json = response.parsed_body

        expect(
          UserHistory.where(
            context: child.id.to_s,
            action: UserHistory.actions[:disable_theme_component],
          ).size,
        ).to eq(1)
        expect(
          UserHistory.where(
            context: child.id.to_s,
            action: UserHistory.actions[:enable_theme_component],
          ).size,
        ).to eq(1)

        expect(json["theme"]["disabled_by"]).to eq(nil)
        expect(json["theme"]["enabled"]).to eq(true)
      end

      it "handles import errors on update" do
        theme.create_remote_theme!(remote_url: "https://example.com/repository")
        theme.save!

        # RemoteTheme is extensively tested, and setting up the test scaffold is a large overhead
        # So use a stub here to test the controller
        RemoteTheme
          .any_instance
          .stubs(:update_from_remote)
          .raises(RemoteTheme::ImportError.new("error message"))
        put "/admin/themes/#{theme.id}.json", params: { theme: { remote_update: true } }
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"].first).to eq("error message")
      end

      it "finishes a placeholder without a child component that is a theme" do
        child_repo = setup_git_repo("about.json" => { name: "Not a component" }.to_json)
        child_url = MockGitImporter.register("https://github.com/discourse/child.git", child_repo)
        add_to_git_repo(
          repo,
          "about.json" => { name: "Private theme", components: [child_url] }.to_json,
        )
        theme.update!(remote_theme: RemoteTheme.create!(remote_url: repo_url))

        put "/admin/themes/#{theme.id}.json", params: { theme: { remote_update: true } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["skipped_components"]).to contain_exactly(
          include("url" => child_url),
        )
        expect(theme.remote_theme.reload).not_to be_placeholder
        expect(theme.reload.child_themes).to be_empty
        expect(RemoteTheme.where(remote_url: child_url)).not_to exist
      ensure
        FileUtils.rm_rf(child_repo)
      end

      it "returns the right error message" do
        theme.update!(component: true)

        put "/admin/themes/#{theme.id}.json", params: { theme: { default: true } }

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"].first).to include(
          I18n.t("themes.errors.component_no_default"),
        )
      end

      it "prevents converting the default theme to a component" do
        SiteSetting.default_theme_id = theme.id

        put "/admin/themes/#{theme.id}.json", params: { theme: { component: true } }

        # should this error message be localized? InvalidParameters :component
        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"].first).to include("component")
      end
    end

    shared_examples "theme update not allowed" do
      it "prevents updates with a 404 response" do
        SiteSetting.default_theme_id = -1

        put "/admin/themes/#{theme.id}.json", params: { id: theme.id, theme: { default: true } }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(SiteSetting.default_theme_id).not_to eq(theme.id)
      end
    end

    context "when logged in as a moderator" do
      fab!(:theme)

      before { sign_in(moderator) }

      include_examples "theme update not allowed"
    end

    context "when logged in as a non-staff user" do
      fab!(:theme)

      before { sign_in(user) }

      include_examples "theme update not allowed"
    end

    context "with theme translations" do
      fab!(:theme) { Fabricate(:theme, component: true) }

      before do
        theme.set_field(
          target: :translations,
          name: "en",
          value: {
            en: {
              resource_intro: "Explore resources",
              greeting: "Hello %{name}",
            },
          }.deep_stringify_keys.to_yaml,
        )
        theme.set_field(
          target: :translations,
          name: "ja",
          value: { ja: { resource_intro: "リソースを見る" } }.deep_stringify_keys.to_yaml,
        )
        theme.save!
        sign_in(admin)
      end

      it "accepts English placeholders omitted by the selected locale's shipped text" do
        theme.set_field(target: :translations, name: "fr", value: "fr:\n  greeting: Bonjour\n")
        theme.save!

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                locale: "fr",
                translations: {
                  greeting: "Bonjour %{name}",
                },
              },
            }

        expect(response.status).to eq(200)
        record =
          theme.theme_translation_overrides.find_by!(locale: "fr", translation_key: "greeting")
        expect(record.value).to eq("Bonjour %{name}")
        expect(record.status).to eq("up_to_date")
      end

      it "rolls back all translation updates when a later key is invalid" do
        theme.set_field(
          target: :settings,
          name: "yaml",
          value: File.read(file_from_fixtures("translatable_objects.yaml", "theme_settings")),
        )
        theme.save!
        object_key = "resource_sections.getting_started.links.guidelines.label"
        I18n.with_locale(:fr) { theme.update_translation("resource_intro", "Existing intro") }
        theme.set_field(
          target: :translations,
          name: "en",
          value:
            "en:\n  resource_intro: Explore resources\n  second: Second\n  greeting: Hello %{name}\n",
        )
        theme.save!

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                locale: "fr",
                translations: {
                  :resource_intro => "Updated intro",
                  :second => "Deuxième",
                  object_key => "Bonjour %{unknown}",
                },
              },
            }

        expect(response.status).to eq(422)
        expect(theme.theme_translation_overrides.reload.pluck(:translation_key, :value)).to eq(
          [["resource_intro", "Existing intro"]],
        )
      end

      it "saves multiple translations with placeholders from the selected locale" do
        theme.set_field(
          target: :translations,
          name: "en",
          value: "en:\n  resource_intro: Explore resources\n  greeting: Welcome\n",
        )
        theme.set_field(
          target: :translations,
          name: "fr",
          value: "fr:\n  resource_intro: Ressources\n  greeting: Bonjour %{name}\n",
        )
        theme.save!

        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                locale: "fr",
                translations: {
                  resource_intro: "Toutes les ressources",
                  greeting: "Bienvenue %{name}",
                },
              },
            }

        expect(response.status).to eq(200)
        expect(
          theme.theme_translation_overrides.reload.pluck(:translation_key, :value),
        ).to contain_exactly(
          ["resource_intro", "Toutes les ressources"],
          ["greeting", "Bienvenue %{name}"],
        )
      end
    end

    context "with a plugin restricting theme edits" do
      fab!(:theme)
      fab!(:locked_theme) { Fabricate(:theme, name: "Locked theme") }
      fab!(:locked_component) { Fabricate(:theme, name: "Locked component", component: true) }

      let(:plugin) { Plugin::Instance.new }
      let(:modifier) do
        proc do |allowed, _guardian, target|
          allowed && [locked_theme.id, locked_component.id].exclude?(target.id)
        end
      end

      before do
        sign_in(admin)
        plugin.register_modifier(:user_guardian_can_edit_theme, &modifier)
      end

      after do
        DiscoursePluginRegistry.unregister_modifier(
          plugin,
          :user_guardian_can_edit_theme,
          &modifier
        )
      end

      it "still allows editing other themes" do
        put "/admin/themes/#{theme.id}.json", params: { theme: { name: "Renamed" } }

        expect(response.status).to eq(200)
        expect(theme.reload.name).to eq("Renamed")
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

      context "when finishing a placeholder that lists a restricted component" do
        let(:locked_url) do
          ThemeStore::GitImporter.new("https://github.com/org/locked-component").url
        end

        before do
          locked_component.update!(remote_theme: RemoteTheme.create!(remote_url: locked_url))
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
      end
    end
  end

  describe "#destroy" do
    fab!(:theme)

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns the right response when an invalid id is given" do
        delete "/admin/themes/9999.json"

        expect(response.status).to eq(404)
      end

      it "deletes the field's javascript cache" do
        theme.set_field(
          target: :common,
          name: :header,
          value: '<script>console.log("test")</script>',
        )
        theme.save!

        javascript_caches =
          theme
            .theme_fields
            .find_by(target_id: Theme.targets[:common], name: :header)
            .raw_javascript_caches
        expect(javascript_caches.length).to eq(1)

        delete "/admin/themes/#{theme.id}.json"

        expect(response.status).to eq(204)
        expect { theme.reload }.to raise_error(ActiveRecord::RecordNotFound)
        expect { javascript_caches[0].reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    shared_examples "theme deletion not allowed" do
      it "prevent deletion with a 404 response" do
        delete "/admin/themes/#{theme.id}.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
        expect(theme.reload).to be_present
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "theme deletion not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "theme deletion not allowed"
    end
  end

  describe "#preview" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "rejects an invalid theme ID" do
        get "/admin/themes/9999/preview.json"

        expect(response.status).to eq(400)
      end
    end

    shared_examples "theme previews inaccessible" do
      it "denies access with a 404 response" do
        theme = Fabricate(:theme)

        get "/admin/themes/#{theme.id}/preview.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "theme previews inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "theme previews inaccessible"
    end
  end

  describe "#update_single_setting" do
    fab!(:theme)

    before do
      theme.set_field(target: :settings, name: :yaml, value: "bg: red")
      theme.save!
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "updates a theme setting" do
        put "/admin/themes/#{theme.id}/setting.json", params: { name: "bg", value: "green" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["bg"]).to eq("green")

        theme.reload
        expect(theme.cached_settings[:bg]).to eq("green")
        user_history = UserHistory.last

        expect(user_history.action).to eq(UserHistory.actions[:change_theme_setting])
      end

      context "with localized tag selections in an objects setting" do
        fab!(:tag) { Fabricate(:tag, name: "cat", locale: "en", public_topic_count: 1) }

        before do
          SiteSetting.tagging_enabled = true
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.content_localization_enabled = true
          admin.update!(locale: "zh_CN")
          Fabricate(:tag_localization, tag:, locale: "zh_CN", name: "猫")
          theme.set_field(target: :settings, name: :yaml, value: <<~YAML)
            tag_styles:
              type: objects
              default: []
              schema:
                name: tag style
                properties:
                  tags:
                    type: tags
          YAML
          theme.save!
        end

        it "saves a localized picker selection by ID while exposing source names" do
          get "/tags/filter/search.json", params: { q: "cat", filterForInput: true }

          expect(response.status).to eq(200)
          selected_tag =
            response.parsed_body.fetch("results").find { |result| result["id"] == tag.id }
          expect(selected_tag).to include("id" => tag.id, "name" => "猫")

          put "/admin/themes/#{theme.id}/setting.json",
              params: {
                name: "tag_styles",
                value: [{ tags: [selected_tag.fetch("id")] }].to_json,
              }

          expect(response.status).to eq(200), response.body
          expect(response.parsed_body.fetch("tag_styles")).to eq([{ "tags" => ["cat"] }])
          expect(theme.reload.settings[:tag_styles].value).to eq([{ "tags" => ["cat"] }])
          expect(UserHistory.last.new_value).to eq([{ tags: [tag.id] }].to_json)
        end

        it "continues to accept canonical name arrays from existing clients" do
          put "/admin/themes/#{theme.id}/setting.json",
              params: {
                name: "tag_styles",
                value: [{ tags: [tag.name] }].to_json,
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body.fetch("tag_styles")).to eq([{ "tags" => ["cat"] }])
          expect(theme.reload.settings[:tag_styles].value).to eq([{ "tags" => ["cat"] }])
        end

        it "does not interpret translated display names as source names" do
          put "/admin/themes/#{theme.id}/setting.json",
              params: {
                name: "tag_styles",
                value: [{ tags: ["猫"] }].to_json,
              }

          expect(response.status).to eq(422)
          expect(response.parsed_body.fetch("errors")).to include(a_string_including("/0/tags"))
          expect(theme.reload.theme_settings.exists?(name: "tag_styles")).to eq(false)
        end

        it "rejects unknown tag IDs without changing the saved setting" do
          theme.update_setting(:tag_styles, [{ tags: [tag.name] }])

          put "/admin/themes/#{theme.id}/setting.json",
              params: {
                name: "tag_styles",
                value: [{ tags: [tag.id, 99_999_999] }].to_json,
              }

          expect(response.status).to eq(422)
          expect(response.parsed_body.fetch("errors")).to include(a_string_including("/0/tags"))
          expect(theme.reload.settings[:tag_styles].value).to eq([{ "tags" => ["cat"] }])
        end

        it "rejects unknown tag names without saving the setting" do
          put "/admin/themes/#{theme.id}/setting.json",
              params: {
                name: "tag_styles",
                value: [{ tags: [tag.name, "unknown-tag"] }].to_json,
              }

          expect(response.status).to eq(422)
          expect(response.parsed_body.fetch("errors")).to include(a_string_including("/0/tags"))
          expect(theme.reload.theme_settings.exists?(name: "tag_styles")).to eq(false)
        end
      end

      it "returns an error for an invalid objects setting value" do
        theme.set_field(
          target: :settings,
          name: "yaml",
          value:
            File.read("#{Rails.root.join("spec/fixtures/theme_settings/objects_settings.yaml")}"),
        )

        theme.save!

        put "/admin/themes/#{theme.id}/setting.json",
            params: {
              name: "objects_setting",
              value: [
                { name: "new_section", links: [{ name: "a" * 21, url: "https://some.url.com" }] },
              ].to_json,
            }

        expect(response.status).to eq(422)

        expect(response.parsed_body["errors"]).to eq(
          ["The property at JSON Pointer '/0/links/0/name' must be at most 20 characters long."],
        )

        put "/admin/themes/#{theme.id}/setting.json",
            params: {
              name: "objects_setting",
              value: "{}",
            }

        expect(response.status).to eq(422)
        expect(theme.reload.settings[:objects_setting].value).to be_an(Array)
      end

      it "updates an objects theme setting" do
        theme.set_field(
          target: :settings,
          name: "yaml",
          value:
            File.read("#{Rails.root.join("spec/fixtures/theme_settings/objects_settings.yaml")}"),
        )

        theme.save!

        put "/admin/themes/#{theme.id}/setting.json",
            params: {
              name: "objects_setting",
              value: [
                { name: "new_section", links: [{ name: "new link", url: "https://some.url.com" }] },
              ].to_json,
            }

        expect(response.status).to eq(200)

        expected_value = [
          {
            "name" => "new_section",
            "links" => [{ "name" => "new link", "url" => "https://some.url.com" }],
          },
        ]
        expect(response.parsed_body).to eq("objects_setting" => expected_value)
        expect(theme.reload.settings[:objects_setting].value).to eq(expected_value)
      end

      it "clears a theme setting" do
        put "/admin/themes/#{theme.id}/setting.json", params: { name: "bg" }
        theme.reload

        expect(response.status).to eq(200)
        expect(theme.cached_settings[:bg]).to eq("")
      end
    end

    shared_examples "theme update not allowed" do
      it "prevents updates with a 404 response" do
        put "/admin/themes/#{theme.id}/setting.json", params: { name: "bg", value: "green" }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))

        theme.reload
        expect(theme.cached_settings[:bg]).to eq("red")
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "theme update not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "theme update not allowed"
    end
  end

  describe "#update_translations" do
    fab!(:theme)

    before do
      theme.set_field(
        target: :translations,
        name: :en,
        value: { en: { group: { hello: "Hello there!" } } }.deep_stringify_keys.to_yaml,
      )
      theme.set_field(
        target: :translations,
        name: :fr,
        value: { fr: { group: { hello: "Bonjour Mes Amis!" } } }.deep_stringify_keys.to_yaml,
      )
      theme.save!
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "updates a theme translation" do
        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                translations: {
                  "group.hello" => "Hello there! updated",
                },
              },
            }

        expect(response.status).to eq(200)
        theme.reload.translations.map { |t| expect(t.value).to eq("Hello there! updated") }
      end

      it "updates a theme translation for the requested locale" do
        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                translations: {
                  "group.hello" => "Hello there! updated",
                },
                locale: "en",
              },
            }

        expect(response.status).to eq(200)
        theme.reload.translations.map { |t| expect(t.value).to eq("Hello there! updated") }
      end

      it "rejects a theme translation with an invalid locale" do
        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                translations: {
                  "group.hello" => "Hello there! updated",
                },
                locale: "foo",
              },
            }

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("invalid_params", message: :locale),
        )
      end

      it "updates another locale without changing the current locale" do
        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                translations: {
                  "group.hello" => "Bonjour Mes Amis! updated",
                },
                locale: "fr",
              },
            }

        expect(response.status).to eq(200)
        theme.reload.translations.map { |t| expect(t.value).to eq("Hello there!") }

        get "/admin/themes/#{theme.id}/translations/fr.json"
        translations = response.parsed_body["translations"]
        expect(translations.first["value"]).to eq("Bonjour Mes Amis! updated")
      end
    end

    shared_examples "theme update not allowed" do
      it "prevents updates with a 404 response" do
        put "/admin/themes/#{theme.id}.json",
            params: {
              theme: {
                translations: {
                  "group.hello" => "Bonjour Mes Amis! updated",
                },
                locale: "fr",
              },
            }
        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "theme update not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "theme update not allowed"
    end
  end

  describe "#get_translations" do
    fab!(:theme)

    before do
      theme.set_field(
        target: :translations,
        name: :en,
        value: { en: { group: { hello: "Hello there!" } } }.deep_stringify_keys.to_yaml,
      )
      theme.save!
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "get translations from theme" do
        get "/admin/themes/#{theme.id}/translations/en.json"
        translations = response.parsed_body["translations"]
        expect(translations.first["value"]).to eq("Hello there!")
      end

      it "fail if get translations from theme with wrong locale" do
        get "/admin/themes/#{theme.id}/translations/foo.json"
        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("errors.messages.invalid_locale", invalid_locale: "foo"),
        )
      end
    end

    shared_examples "get theme translations not allowed" do
      it "prevents updates with a 404 response" do
        get "/admin/themes/#{theme.id}/translations/en.json"
        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "get theme translations not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "get theme translations not allowed"
    end
  end

  describe "#bulk_destroy" do
    fab!(:theme) { Fabricate(:theme, name: "Awesome Theme") }
    fab!(:theme_2) { Fabricate(:theme, name: "Another awesome Theme") }
    let(:theme_ids) { [theme.id, theme_2.id] }

    before { sign_in(admin) }

    it "destroys all selected the themes" do
      expect do
        delete "/admin/themes/bulk_destroy.json", params: { theme_ids: theme_ids }
      end.to change { Theme.count }.by(-2)
      expect(response.status).to eq(204)
    end

    it "does not destroy any themes if any of them is a system theme" do
      theme.update_columns(id: -10)
      expect do
        delete "/admin/themes/bulk_destroy.json", params: { theme_ids: theme_ids }
      end.not_to change { Theme.count }
      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"]).to eq(
        ["Theme ids " + I18n.t("errors.messages.must_all_be_positive")],
      )
    end

    it "logs the theme destroy action for each theme" do
      StaffActionLogger.any_instance.expects(:log_theme_destroy).twice
      delete "/admin/themes/bulk_destroy.json", params: { theme_ids: theme_ids }
      expect(response.status).to eq(204)
    end
  end

  describe "#objects_setting_metadata" do
    fab!(:theme)

    let(:theme_setting) do
      yaml = File.read("#{Rails.root.join("spec/fixtures/theme_settings/objects_settings.yaml")}")
      theme.set_field(target: :settings, name: "yaml", value: yaml)
      theme.save!
      theme.settings
    end

    it "returns 404 if user is not an admin" do
      get "/admin/themes/#{theme.id}/objects_setting_metadata/objects_with_categories.json"

      expect(response.status).to eq(404)

      sign_in(user)

      get "/admin/themes/#{theme.id}/objects_setting_metadata/objects_with_categories.json"

      expect(response.status).to eq(404)

      sign_in(moderator)

      get "/admin/themes/#{theme.id}/objects_setting_metadata/objects_with_categories.json"

      expect(response.status).to eq(404)
    end

    context "when user is an admin" do
      before { sign_in(admin) }

      it "returns 400 if the `id` param is not the id of a valid theme" do
        get "/admin/themes/some_invalid_id/objects_setting_metadata/objects_with_categories.json"

        expect(response.status).to eq(400)
      end

      it "returns 400 if the `setting_name` param does not match a valid setting" do
        get "/admin/themes/#{theme.id}/objects_setting_metadata/some_invalid_setting_name.json"

        expect(response.status).to eq(400)
      end

      it "returns 200 with the right `property_descriptions` attributes" do
        theme.set_field(
          target: :translations,
          name: "en",
          value:
            File.read("#{Rails.root.join("spec/fixtures/theme_locales/objects_settings/en.yaml")}"),
        )

        theme.save!

        theme_setting

        get "/admin/themes/#{theme.id}/objects_setting_metadata/objects_setting.json"

        expect(response.status).to eq(200)

        expect(response.parsed_body["property_descriptions"]).to eq(
          {
            "links.child_links.title.description" => "Title of the child link",
            "links.child_links.title.label" => "Title",
            "links.name.description" => "Name of the link",
            "links.name.label" => "Name",
            "links.url.description" => "URL of the link",
            "links.url.label" => "URL",
            "name.description" => "Section Name",
            "name.label" => "Name",
          },
        )
      end

      it "returns 200 with the right `categories` attribute for a theme setting with categories propertoes" do
        category_1 = Fabricate(:category)
        category_2 = Fabricate(:category)
        category_3 = Fabricate(:category)

        theme_setting[:objects_with_categories].value = [
          {
            "category_ids" => [category_1.id, category_2.id],
            "child_categories" => [{ "category_ids" => [category_3.id] }],
          },
        ]

        get "/admin/themes/#{theme.id}/objects_setting_metadata/objects_with_categories.json"

        expect(response.status).to eq(200)

        categories = response.parsed_body["categories"]

        expect(categories.keys.map(&:to_i)).to contain_exactly(
          category_1.id,
          category_2.id,
          category_3.id,
        )

        expect(categories[category_1.id.to_s]["name"]).to eq(category_1.name)
        expect(categories[category_2.id.to_s]["name"]).to eq(category_2.name)
        expect(categories[category_3.id.to_s]["name"]).to eq(category_3.name)
      end
    end
  end

  describe "#schema" do
    fab!(:theme)
    fab!(:theme_component) { Fabricate(:theme, component: true) }

    before { sign_in(admin) }

    it "returns 200 when customizing a theme's setting of objects type" do
      get "/admin/customize/themes/#{theme.id}/schema/some_setting_name"

      expect(response.status).to eq(200)
    end

    it "returns 200 when customizing a theme component's setting of objects type" do
      get "/admin/customize/components/#{theme_component.id}/schema/some_setting_name"

      expect(response.status).to eq(200)
    end
  end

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

    context "with a plugin restricting theme edits" do
      fab!(:locked_theme) { Fabricate(:theme, name: "Locked theme") }
      fab!(:locked_component) { Fabricate(:theme, name: "Locked component", component: true) }

      let(:plugin) { Plugin::Instance.new }
      let(:modifier) do
        proc do |allowed, _guardian, target|
          allowed && [locked_theme.id, locked_component.id].exclude?(target.id)
        end
      end

      before do
        sign_in(admin)
        plugin.register_modifier(:user_guardian_can_edit_theme, &modifier)
      end

      after do
        DiscoursePluginRegistry.unregister_modifier(
          plugin,
          :user_guardian_can_edit_theme,
          &modifier
        )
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
end
