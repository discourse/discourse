# frozen_string_literal: true

class Admin::SearchLogsController < Admin::StaffController
  def index
    period = params[:period] || "all"
    search_type = params[:search_type] || "all"
    logs = SearchLog.trending(period.to_sym, search_type.to_sym, **date_range)
    render_serialized(logs, SearchLogsSerializer)
  end

  def term
    params.require(:term)

    term = params[:term]
    period = params[:period] || "quarterly"
    search_type = params[:search_type] || "all"

    details = SearchLog.term_details(term, period.to_sym, search_type.to_sym, **date_range)
    raise Discourse::NotFound if details.blank?

    result = Search.execute(params[:term], guardian: guardian)
    details[:search_result] = serialize_data(result, GroupedSearchResultSerializer, result: result)
    render_json_dump(term: details)
  end

  private

  # Both days are included. Without them, the period applies.
  def date_range
    return {} if params[:start_date].blank? || params[:end_date].blank?
    { start_date: params[:start_date].to_date, end_date: params[:end_date].to_date }
  rescue Date::Error
    raise Discourse::InvalidParameters.new(:start_date)
  end
end
