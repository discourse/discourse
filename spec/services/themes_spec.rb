# frozen_string_literal: true

RSpec.describe ThemesInstallTask do
  fab!(:admin)

  describe ".new" do
    THEME_NAME = "awesome theme"

    def about_json(
      love_color: "FAFAFA",
      tertiary_low_color: "FFFFFF",
      color_scheme_name: "Amazing",
      about_url: "https://www.site.com/about",
      component: false
    )
      <<~JSON
        {
          "name": "#{THEME_NAME}",
          "about_url": "#{about_url}",
          "license_url": "https://www.site.com/license",
          "theme_version": "1.0",
          "minimum_discourse_version": "1.0.0",
          "assets": {
            "font": "assets/font.woff2"
          },
          "component": "#{component}",
          "color_schemes": {
            "#{color_scheme_name}": {
              "love": "#{love_color}",
              "tertiary-low": "#{tertiary_low_color}"
            }
          },
          "modifiers": {
            "serialize_topic_excerpts": true
          }
        }
      JSON
    end

    fab!(:scss_data) { "@font-face { font-family: magic; src: url($font)}; body {color: fuchsia;}" }

    fab!(:theme_repo_template) do
      repo =
        setup_git_repo(
          "about.json" => about_json,
          "desktop/desktop.scss" => scss_data,
          "scss/oldpath.scss" => ".class2{color:blue}",
          "stylesheets/file.scss" => ".class1{color:red}",
          "stylesheets/empty.scss" => "",
          "javascripts/discourse/controllers/test.js" => "console.log('test');",
          "common/header.html" => "I AM HEADER",
          "common/random.html" => "I AM SILLY",
          "common/embedded.scss" => "EMBED",
          "assets/font.woff2" => "FAKE FONT",
          "settings.yaml" => "boolean_setting: true",
          "locales/en.yml" => "sometranslations",
        )
      FileUtils.mv(repo, concurrency_safe_tmp_dir)
      File.join(concurrency_safe_tmp_dir, File.basename(repo))
    end

    fab!(:component_repo_template) do
      repo =
        setup_git_repo(
          "about.json" => about_json(component: true),
          "desktop/desktop.scss" => scss_data,
          "scss/oldpath.scss" => ".class2{color:blue}",
          "stylesheets/file.scss" => ".class1{color:red}",
          "stylesheets/empty.scss" => "",
          "javascripts/discourse/controllers/test.js" => "console.log('test');",
          "common/header.html" => "I AM HEADER",
          "common/random.html" => "I AM SILLY",
          "common/embedded.scss" => "EMBED",
          "assets/font.woff2" => "FAKE FONT",
          "settings.yaml" => "boolean_setting: true",
          "locales/en.yml" => "sometranslations",
        )
      FileUtils.mv(repo, concurrency_safe_tmp_dir)
      File.join(concurrency_safe_tmp_dir, File.basename(repo))
    end

    let(:theme_repo) do
      Dir
        .mktmpdir("theme-", concurrency_safe_tmp_dir)
        .tap { |repo| FileUtils.cp_r("#{theme_repo_template}/.", repo) }
    end

    let(:theme_repo_url) do
      url = MockGitImporter.register("https://example.com/theme_repo.git", theme_repo)
      FinalDestination.stubs(:resolve).with(url).returns(URI.parse(url))
      url
    end

    let(:component_repo) do
      Dir
        .mktmpdir("component-", concurrency_safe_tmp_dir)
        .tap { |repo| FileUtils.cp_r("#{component_repo_template}/.", repo) }
    end

    let(:component_repo_url) do
      url = MockGitImporter.register("https://example.com/component_repo.git", component_repo)
      FinalDestination.stubs(:resolve).with(url).returns(URI.parse(url))
      url
    end

    it "gracefully fails" do
      ThemesInstallTask.install(nothing: "fail!")
      expect(Theme.where(name: "fail!").exists?).to eq(false)
    end

    around(:each) { |group| MockGitImporter.with_mock { group.run } }

    describe "no options" do
      it "installs a theme" do
        ThemesInstallTask.install(some_theme: theme_repo_url)
        expect(Theme.where(name: THEME_NAME).exists?).to eq(true)
      end
    end

    describe "with options" do
      it "installs a theme from only a url" do
        ThemesInstallTask.install({ some_theme: { url: theme_repo_url } })
        expect(Theme.where(name: THEME_NAME).exists?).to eq(true)
      end

      it "does not set the theme to default if the key/value is not present" do
        ThemesInstallTask.install({ some_theme: { url: theme_repo_url } })
        theme = Theme.find_by(name: THEME_NAME)
        expect(theme.default?).to eq(false)
      end

      it "sets the theme to default if the key/value is true" do
        ThemesInstallTask.install({ some_theme: { url: theme_repo_url, default: true } })
        theme = Theme.find_by(name: THEME_NAME)
        expect(theme.default?).to eq(true)
      end

      it "installs theme components, but does not add them to themes" do
        ThemesInstallTask.install({ some_theme: { url: component_repo_url } })
        theme = Theme.find_by(name: THEME_NAME)
        expect(theme.component).to eq(true)
      end

      it 'adds component to all themes if "add_to_all_themes" is true' do
        ThemesInstallTask.install(
          { some_theme: { url: component_repo_url, add_to_all_themes: true } },
        )
        theme = Theme.find_by(name: THEME_NAME)
        Theme
          .where(component: false)
          .each do |parent_theme|
            expect(
              ChildTheme.find_by(parent_theme_id: parent_theme.id, child_theme_id: theme.id).nil?,
            ).to eq(false)
          end
      end

      it "updates theme fields" do
        ThemesInstallTask.install({ some_theme: component_repo_url })
        theme = Theme.find_by(name: THEME_NAME)
        remote = theme.remote_theme

        scss = "body { background-color: black; }"

        expect(theme.theme_fields.find_by(name: "scss", value: scss)).to be_nil

        File.write("#{component_repo}/common/common.scss", scss)

        `cd #{component_repo} && git add common/common.scss`
        `cd #{component_repo} && git commit -am "update"`

        remote.update_remote_version
        expect(remote.commits_behind).to eq(1)
        expect(remote.remote_version).to eq(`cd #{component_repo} && git rev-parse HEAD`.strip)

        ThemesInstallTask.install({ some_theme: component_repo_url })

        expect(theme.theme_fields.find_by(name: "scss", value: scss)).not_to be_nil
        expect(remote.reload.commits_behind).to eq(0)
      end
    end
  end

  describe ".install" do
    context "when the theme has been staged as a placeholder" do
      let(:url) { "https://github.com/discourse/private-theme.git" }
      let(:child_url) { "https://github.com/discourse/child.git" }
      let(:repo) do
        setup_git_repo("about.json" => { name: "Private theme", components: [child_url] }.to_json)
      end
      let!(:placeholder) do
        Fabricate(
          :theme,
          remote_theme: RemoteTheme.create!(remote_url: url, private_key: "private key"),
        )
      end

      around(:each) { |example| MockGitImporter.with_mock { example.run } }

      before { MockGitImporter.register(url, repo) }

      after { FileUtils.rm_rf(repo) }

      it "finishes the installation with its child components" do
        child_repo = setup_git_repo("about.json" => { name: "Child", component: true }.to_json)
        MockGitImporter.register(child_url, child_repo)

        _log, counts = ThemesInstallTask.install({ private_theme: url })

        expect(counts).to include(updated: 1, errors: 0)
        expect(placeholder.reload.child_themes.map(&:name)).to contain_exactly("Child")
      ensure
        FileUtils.rm_rf(child_repo)
      end

      it "logs the child components it couldn't install" do
        private_child_url = "https://github.com/discourse/private-child.git"
        add_to_git_repo(
          repo,
          "about.json" => { name: "Private theme", components: [private_child_url] }.to_json,
        )

        log, counts = ThemesInstallTask.install({ private_theme: url })

        expect(counts).to include(updated: 1, errors: 0)
        expect(log).to include(
          "private_theme: couldn't install component #{private_child_url}: #{I18n.t("themes.import_error.git")}",
        )
      end

      it "counts a theme that can't be saved as an error and carries on" do
        add_to_git_repo(
          repo,
          "about.json" => { name: "Private component", component: true }.to_json,
        )
        placeholder.set_default!
        other_repo = setup_git_repo("about.json" => { name: "Other theme" }.to_json)
        other_url = MockGitImporter.register("https://github.com/discourse/other.git", other_repo)

        _log, counts = ThemesInstallTask.install({ private_theme: url, other_theme: other_url })

        expect(counts).to include(installed: 1, updated: 0, errors: 1)
        expect(placeholder.remote_theme.reload).to be_placeholder
      ensure
        FileUtils.rm_rf(other_repo)
      end
    end
  end

  describe "#theme_exists?" do
    it "can use https or ssh and find the same repo" do
      remote_theme =
        RemoteTheme.create!(
          remote_url: "https://github.com/org/testtheme.git",
          local_version: "a2ec030e551fc8d8579790e1954876fe769fe40a",
          remote_version: "21122230dbfed804067849393c3332083ddd0c07",
          commits_behind: 2,
        )
      Fabricate(:theme, remote_theme: remote_theme, user: admin)

      # https
      installer = ThemesInstallTask.new({ url: "https://github.com/org/testtheme" })
      expect(installer.theme_exists?).to eq(true)

      # ssh
      installer = ThemesInstallTask.new({ url: "git@github.com:org/testtheme.git" })
      expect(installer.theme_exists?).to eq(true)
    end
  end
end
