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

  it "places settings only on tabs of the new admin navigation" do
    # An Advanced tab lists the advanced settings of its feature's other tabs.
    core_settings_tabs =
      AdminFeatures.core[:features].flat_map do |feature|
        feature[:tabs]
          .select { _1[:has_settings] && !_1[:advanced] }
          .map { "#{feature[:item][:id]}/#{_1[:id]}" }
      end

    plugin_tabs =
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].flat_map do |file|
        features = YAML.load_file(file)
        Array(features["features"]).flat_map do |f|
          f["tabs"].map { "#{f["item"]["id"]}/#{_1["id"]}" }
        end + Array(features["tabs"]).map { "#{_1["item"]}/#{_1["tab"]["id"]}" }
      end

    files = [site_setting_file, *Dir[Rails.root.join("plugins/*/config/settings.yml")]]
    placed =
      files
        .flat_map do |file|
          YAML
            .load_file(file, aliases: true)
            .values
            .grep(Hash)
            .flat_map { |category| category.values.grep(Hash).filter_map { _1["admin_tab"] } }
        end
        .uniq

    # A plugin's settings without an `admin_tab` sit on its `settings_tab`.
    placed |=
      Dir[Rails.root.join("plugins/*/config/admin_features.yml")].filter_map do
        AdminFeatures.load(_1)[:settings_tab]
      end

    expect(core_settings_tabs - placed).to be_empty
    expect(placed - core_settings_tabs - plugin_tabs).to be_empty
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
