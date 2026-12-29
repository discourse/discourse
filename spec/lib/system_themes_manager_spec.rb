# frozen_string_literal: true

RSpec.describe SystemThemesManager do
  # This is necessary since the theme settings migrations happen
  # when `SystemThemesManager.sync!` is called as part of app boot,
  # and we want to ensure that any previous migration records for the core themes are cleared to properly test idempotency.
  before { ThemeSettingsMigration.where(theme_id: Theme::CORE_THEMES.values).delete_all }

  it "syncs core themes idempotently, preserves palette changes, re-enables disabled themes, and handles existing migrations" do
    Theme.delete_all
    # seeding makes palettes selectable; syncing must leave that to the site
    ColorScheme.update_all(user_selectable: false)

    expect { SystemThemesManager.sync! }.to change { Theme.system.count }.by(
      Theme::CORE_THEMES.size,
    )

    expect(Theme.horizon_theme.color_scheme.name).to eq("Horizon")
    expect(Theme.horizon_theme.dark_color_scheme.name).to eq("Horizon Dark")
    expect(ThemeSettingsMigration.where(theme_id: Theme::CORE_THEMES.values)).to be_present

    Theme.horizon_theme.update_column(:enabled, false)

    expect { SystemThemesManager.sync! }.not_to change {
      [Theme.count, ThemeSettingsMigration.count]
    }

    horizon = Theme.horizon_theme
    expect(horizon.enabled).to be true
    expect(horizon.color_scheme.name).to eq("Horizon")
    expect(horizon.dark_color_scheme.name).to eq("Horizon Dark")
    expect(horizon.color_scheme.user_selectable).to be false
    expect(horizon.color_schemes.where(name: "Horizon Dark").first.user_selectable).to be false
    expect(horizon.color_schemes.where(user_selectable: false).count).to eq(12)

    horizon.update!(color_scheme: nil, dark_color_scheme: nil)
    ThemeSettingsMigration.where(theme_id: horizon.id).delete_all

    expect { SystemThemesManager.sync! }.to change {
      ThemeSettingsMigration.where(theme_id: horizon.id).count
    }.from(0)
    expect(Theme.system.count).to eq(Theme::CORE_THEMES.size)

    expect(Theme.horizon_theme.color_scheme).to eq(nil)
    expect(Theme.horizon_theme.dark_color_scheme).to eq(nil)
  end

  describe ".seed_test_themes!" do
    it "seeds core themes and palettes without importing fields, and supports full sync afterwards" do
      Theme.delete_all
      ThemeModifierSet.where(theme_id: Theme::CORE_THEMES.values).delete_all
      ColorScheme.where(theme_id: Theme::CORE_THEMES.values).delete_all

      expect { SystemThemesManager.seed_test_themes! }.to change { Theme.system.count }.by(
        Theme::CORE_THEMES.size,
      )

      horizon = Theme.horizon_theme
      expect(horizon.enabled).to be true
      expect(horizon.color_scheme.name).to eq("Horizon")
      expect(horizon.dark_color_scheme.name).to eq("Horizon Dark")
      expect(horizon.color_schemes.count).to eq(12)
      expect(horizon.theme_modifier_set.serialize_topic_excerpts).to be true
      expect(ThemeField.where(theme_id: Theme::CORE_THEMES.values)).to be_empty

      seeded_modifiers = horizon.theme_modifier_set.attributes.except("id", "theme_id")

      expect { SystemThemesManager.seed_test_themes! }.not_to change {
        [Theme.count, ColorScheme.count]
      }

      SystemThemesManager.sync_theme!("horizon")
      expect(ThemeField.where(theme_id: horizon.id)).to be_present
      expect(ThemeSettingsMigration.where(theme_id: horizon.id)).to be_present
      expect(horizon.reload.theme_modifier_set.attributes.except("id", "theme_id")).to eq(
        seeded_modifiers,
      )
    end
  end
end
