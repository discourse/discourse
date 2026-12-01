# frozen_string_literal: true

# Saves a theme from the list of popular themes (see PopularThemes) as an
# appearance change without making it the default, so it can be previewed,
# then made live with AppearanceChange::Activate and switched back with
# AppearanceChange::Revert.
#
# A theme the site doesn't have yet is installed first. One it already has is
# used as it is, never installed a second time, and stays when the change is
# removed. A change already saved for it and not yet made live is reused.
#
# It can also switch the site to a theme it already has, either one of the
# core themes, such as Horizon, or any other theme by id, which are never
# installed.
class AppearanceChange::InstallTheme
  include Service::Base

  CORE_THEMES = Theme::CORE_THEMES.slice("foundation", "horizon").freeze

  params do
    attribute :remote_url, :string
    attribute :core_theme, :string
    attribute :theme_id, :integer
    attribute :approved_target, :string

    validates :core_theme, inclusion: { in: CORE_THEMES.keys }, allow_nil: true
    validate :one_theme

    private

    def one_theme
      errors.add(:remote_url, :blank) if [remote_url, core_theme, theme_id].count(&:present?) != 1
    end
  end

  only_if(:popular_theme_requested) { model :popular_theme }
  model :installed_theme, optional: true
  only_if(:site_theme_requested) { policy :site_theme_exists }
  policy :approved_target_matches

  only_if(:needs_install) do
    policy :can_create_theme
    policy :allowed_theme_repo
    step :import_theme
  end

  only_if(:already_installed) do
    policy :can_edit_theme
    policy :not_default
  end

  model :appearance_change, :find_or_create_appearance_change

  private

  def popular_theme_requested(params:)
    params.remote_url.present?
  end

  # a theme the site has, which is never installed
  def site_theme_requested(params:)
    params.core_theme.present? || params.theme_id.present?
  end

  def fetch_popular_theme(params:)
    PopularThemes.themes.find { |entry| entry[:remote_url] == params.remote_url }
  end

  def fetch_installed_theme(params:)
    if params.core_theme.present?
      return Theme.find_by(id: CORE_THEMES.fetch(params.core_theme), component: false)
    end
    return Theme.find_by(id: params.theme_id, component: false) if params.theme_id.present?

    url = context[:popular_theme][:remote_url].downcase
    Theme
      .where(component: false)
      .joins(:remote_theme)
      .where("lower(remote_themes.remote_url) IN (?)", [url, "#{url}.git"])
      .order(:id)
      .first
  end

  def site_theme_exists(installed_theme:)
    installed_theme.present?
  end

  def approved_target_matches(params:, installed_theme:)
    params.approved_target.nil? ||
      params.approved_target == (installed_theme&.id&.to_s || "install")
  end

  def needs_install(installed_theme:)
    installed_theme.nil?
  end

  def already_installed(installed_theme:)
    installed_theme.present?
  end

  def can_create_theme(guardian:)
    guardian.can_create_theme?
  end

  def allowed_theme_repo(guardian:, popular_theme:)
    guardian.allowed_theme_repo_import?(popular_theme[:remote_url])
  end

  def can_edit_theme(guardian:, installed_theme:)
    guardian.can_edit_theme?(installed_theme)
  end

  def not_default(installed_theme:)
    !installed_theme.default?
  end

  def import_theme(guardian:, popular_theme:)
    theme = RemoteTheme.import_theme(popular_theme[:remote_url], guardian.user, guardian:)
    StaffActionLogger.new(guardian.user).log_theme_change(nil, theme)
    context[:installed_theme] = theme
    context[:imported] = true
  rescue RemoteTheme::ImportError => e
    fail!(e.message)
  end

  def find_or_create_appearance_change(guardian:, installed_theme:)
    installed_theme.with_lock do
      existing =
        AppearanceChange
          .where(kind: %i[installed_theme existing_theme], theme: installed_theme)
          .drafts
          .order(:id)
          .last
      if existing
        existing.touch
        next existing
      end

      AppearanceChange.create(
        kind: context[:imported] ? :installed_theme : :existing_theme,
        name: installed_theme.name,
        theme: installed_theme,
        light_color_scheme_id: installed_theme.color_scheme_id,
        dark_color_scheme_id: installed_theme.dark_color_scheme_id,
        site_settings: {
        },
        user: guardian.user,
      )
    end
  end
end
