# frozen_string_literal: true

require_relative "../../db/migrate/20261201053608_copy_documentation_site_settings"

RSpec.describe CopyDocumentationSiteSettings do
  let(:boolean_type) { SiteSettings::TypeSupervisor.types[:bool] }
  let(:string_type) { SiteSettings::TypeSupervisor.types[:string] }

  def migrate
    migration = described_class.new
    migration.suppress_messages { migration.up }
  end

  it "copies each saved setting and group target while retaining the legacy rows" do
    settings = [
      ["enabled", boolean_type, "t"],
      ["docs_legacy_enabled", boolean_type, "t"],
      ["simple_mode", boolean_type, "f"],
      ["index_editor", boolean_type, "t"],
      ["homepage", string_type, "/c/guides/10"],
    ]
    legacy_settings =
      settings.map { |suffix, type, value| ["doc_categories_#{suffix}", type, value] }
    renamed_settings =
      settings.map { |suffix, type, value| ["documentation_#{suffix}", type, value] }
    SiteSetting.insert_all!(
      legacy_settings.map { |name, data_type, value| { name:, data_type:, value: } },
    )
    SiteSettingGroup.insert_all!([{ name: "doc_categories_simple_mode", group_ids: "1|3" }])

    migrate

    expected = legacy_settings + renamed_settings
    expect(
      SiteSetting.where(name: expected.map(&:first)).pluck(:name, :data_type, :value),
    ).to contain_exactly(*expected)
    expect(
      SiteSettingGroup.where(name: %w[doc_categories_simple_mode documentation_simple_mode]).pluck(
        :name,
        :group_ids,
      ),
    ).to contain_exactly(%w[doc_categories_simple_mode 1|3], %w[documentation_simple_mode 1|3])
  end

  it "preserves settings and group targets already saved under the new names" do
    SiteSetting.insert_all!(
      [
        { name: "doc_categories_homepage", data_type: string_type, value: "/legacy" },
        { name: "documentation_homepage", data_type: string_type, value: "/current" },
      ],
    )
    SiteSettingGroup.insert_all!(
      [
        { name: "doc_categories_simple_mode", group_ids: "1" },
        { name: "documentation_simple_mode", group_ids: "3" },
      ],
    )

    2.times { migrate }

    expect(SiteSetting.find_by!(name: "documentation_homepage").value).to eq("/current")
    expect(SiteSettingGroup.find_by!(name: "documentation_simple_mode").group_ids).to eq("3")
    expect(SiteSetting.exists?(name: "documentation_enabled")).to eq(false)
  end
end
