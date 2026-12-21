# frozen_string_literal: true

RSpec.describe "site setting integrity checks" do
  let(:site_setting_file) { Rails.root.join("config/site_settings.yml").to_s }
  let(:yaml) { YAML.load_file(site_setting_file) }

  shared_examples "validating optional setting flags" do |property:|
    it "allows only true or an omitted flag" do
      yaml.each_value do |category|
        category.each_value do |setting|
          next unless setting.is_a?(Hash)
          expect(setting[property] == nil || setting[property] == true).to be_truthy
        end
      end
    end
  end

  context "for the hidden property" do
    include_examples "validating optional setting flags", property: "hidden"
  end

  context "for the client property" do
    include_examples "validating optional setting flags", property: "client"
  end

  # Reads the registry as text (items at 8 spaces, their tabs at 12) so the
  # check runs without loading JS.
  it "places settings only on tabs of the new admin navigation" do
    registry = File.read(Rails.root.join("frontend/discourse/admin/lib/admin-ia.js"))
    item = nil
    core_settings_tabs =
      registry
        .lines
        .each_cons(2)
        .filter_map do |line, following|
          item = $1 if line =~ /^ {8}id: "(.+)"/
          "#{item}/#{$1}" if line =~ /^ {12}id: "(.+)"/ && following.include?("hasSettings: true")
        end

    plugin_tabs =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].flat_map do |file|
        features = YAML.load_file(file)
        Array(features["features"]).flat_map do |f|
          f["tabs"].map { "#{f["item"]["id"]}/#{_1["id"]}" }
        end + Array(features["tabs"]).map { "#{_1["item"]}/#{_1["tab"]["id"]}" }
      end

    # A plugin's settings without an `admin_tab` sit on its `settings_tab`, as
    # SiteSetting.load_settings places them.
    files = [site_setting_file, *Dir[Rails.root.join("plugins/*/config/settings.yml")]]
    placed =
      files
        .flat_map do |file|
          plugin = file.start_with?(Rails.root.join("plugins").to_s)
          settings_tab = plugin && SiteSetting.plugin_settings_tab(file)
          tabs = []
          SiteSettings::YamlLoader
            .new(file)
            .load do |_category, _name, _default, opts|
              opts = SiteSetting.plugin_admin_placement(opts, settings_tab) if plugin
              tabs << opts[:admin_tab] if opts[:admin_tab]
            end
          tabs
        end
        .uniq

    expect(core_settings_tabs).not_to be_empty
    expect(core_settings_tabs - placed).to be_empty
    expect(placed - core_settings_tabs - plugin_tabs).to be_empty
  end

  # parity: <area>.settings
  # Areas and categories of the settings pages the new navigation replaces.
  it "places every visible setting those pages list on a tab" do
    areas = %w[
      analytics
      api_keys
      authenticators
      badges
      categories_and_tags
      discourseconnect
      email
      embedding
      emojis
      experimental
      flags
      gifs
      group_permissions
      interface
      legal
      localization
      login
      mcp
      navigation
      notifications
      permalinks
      posts_and_topics
      reports
      sharing
      site_admin
      stats_and_thresholds
      trust_levels
      user_defaults
      users
    ]
    categories = %w[developer files groups onebox rate_limits search security spam]

    unplaced =
      yaml.flat_map do |category, settings|
        settings.filter_map do |name, setting|
          setting = { "default" => setting } if !setting.is_a?(Hash)
          next if setting["hidden"] || setting["admin_tab"]
          listed =
            categories.include?(category) || setting["area"].to_s.split("|").intersect?(areas)
          name if listed
        end
      end

    expect(unplaced).to eq([])
  end

  it "has no duplicate keys" do
    duplicates = DuplicateKeyFinder.new.find_duplicates(site_setting_file)
    expect(duplicates).to be_empty
  end

  it "guards every auth provider enable setting, and nothing else" do
    files = [site_setting_file]
    files.concat(Discourse.plugins.map { File.join(it.directory, "config/settings.yml") })

    validators = {}
    files
      .select { File.exist?(it) }
      .each do |file|
        YAML
          .load_file(file, aliases: true)
          .each_value do |category|
            next if !category.is_a?(Hash)
            category.each do |name, setting|
              validators[name.to_sym] = setting["validator"] if setting.is_a?(Hash)
            end
          end
      end

    guarded =
      Discourse.authenticators.select { it.required_settings.present? }.map(&:enable_setting)

    expect(guarded.reject { validators[it].present? }).to be_empty
    expect(
      validators.select { |_, v| v == "AuthProviderCredentialsValidator" }.keys - guarded,
    ).to be_empty
  end

  it "no locale default has different type than default or invalid key" do
    yaml.each_value do |category|
      category.each do |setting_name, setting|
        next unless setting.is_a?(Hash)
        if setting["locale_default"]
          setting["locale_default"].each_pair do |k, v|
            expect(LocaleSiteSetting.valid_value?(k.to_s)).to be_truthy,
            "'#{k}' is not a valid locale_default key for '#{setting_name}' site setting"

            case setting["default"]
            when TrueClass, FalseClass
              expect(v.class == TrueClass || v.class == FalseClass).to be_truthy
            else
              expect(v).to be_a_kind_of(setting["default"].class)
            end
          end
        end
      end
    end
  end
end
