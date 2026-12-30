# frozen_string_literal: true

class AdminDashboardSectionLoader
  def self.build(section_id:, current_user:, start_date:, end_date:)
    new(
      section_id: section_id,
      current_user: current_user,
      start_date: start_date,
      end_date: end_date,
    ).build
  end

  def initialize(section_id:, current_user:, start_date:, end_date:)
    @section_id = section_id
    @current_user = current_user
    @start_date = start_date
    @end_date = end_date
  end

  def build
    { id: section_id, data: section_data }
  rescue StandardError => e
    Discourse.warn_exception(
      e,
      message: "Failed to build admin dashboard section",
      env: {
        section_id: section_id,
      },
    )
    { id: section_id, error: true }
  end

  private

  attr_reader :section_id, :current_user, :start_date, :end_date

  def section_data
    case section_id
    when "highlights"
      AdminDashboardHighlights.build(start_date: start_date, end_date: end_date)
    when "traffic"
      AdminDashboardSiteTraffic.build(
        start_date: start_date,
        end_date: end_date,
        guardian: current_user.guardian,
      )
    when "engagement"
      AdminDashboardEngagement.build(
        start_date: start_date,
        end_date: end_date,
        current_user: current_user,
      )
    when "reports"
      AdminDashboard::Reports::Section.build(guardian: current_user.guardian)
    when "search"
      AdminDashboardSearch.build(start_date: start_date, end_date: end_date)
    when "system"
      AdminDashboardSystem.build(guardian: current_user.guardian)
    else
      section = DiscoursePluginRegistry.admin_dashboard_sections.find { |s| s[:id] == section_id }
      section&.dig(:loader)&.call(
        start_date: start_date,
        end_date: end_date,
        current_user: current_user,
      )
    end
  end
end
